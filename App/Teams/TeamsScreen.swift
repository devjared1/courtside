import StatKit
import SwiftUI

struct TeamsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var isAdding = false
    @State private var newName = ""
    @State private var newIsMine = true

    var body: some View {
        NavigationStack {
            Group {
                if model.teams.isEmpty {
                    ContentUnavailableView {
                        Label("No teams yet", systemImage: "person.3")
                    } description: {
                        Text("Add your team and its roster before the first game.")
                    } actions: {
                        Button("Add team") { add(isMine: true) }.buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        section("My teams", model.myTeams, isMine: true)
                        section("Opponents", model.opponents, isMine: false)
                    }
                }
            }
            .navigationTitle("Teams")
            .navigationDestination(for: UUID.self) { TeamScreen(teamID: $0) }
            .alert(newIsMine ? "New team" : "New opponent", isPresented: $isAdding) {
                TextField("Team name", text: $newName)
                Button("Add") {
                    if !newName.trimmed.isEmpty { model.saveTeam(Team(name: newName.trimmed, isMine: newIsMine)) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func section(_ title: String, _ teams: [Team], isMine: Bool) -> some View {
        Section(title) {
            ForEach(teams) { team in
                NavigationLink(value: team.id) {
                    LabeledContent(team.name, value: "\(team.activePlayers.count) players")
                }
            }
            Button(isMine ? "Add team" : "Add opponent") { add(isMine: isMine) }
        }
    }

    private func add(isMine: Bool) {
        newName = ""
        newIsMine = isMine
        isAdding = true
    }
}

private struct TeamScreen: View {
    let teamID: UUID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: Sheet?
    @State private var isDeleting = false

    private enum Sheet: Identifiable {
        case add, paste
        case edit(Player)
        var id: String { "\(self)" }
    }

    var body: some View {
        if let team = model.teams.first(where: { $0.id == teamID }) {
            content(team)
        } else {
            ContentUnavailableView("This team was deleted", systemImage: "trash")
        }
    }

    private func content(_ team: Team) -> some View {
        List {
            Section("Name") {
                TextField("Team name", text: Binding(
                    get: { team.name },
                    set: { name in update { $0.name = name } }
                ))
            }
            Section {
                ForEach(team.activePlayers) { player in
                    Button { sheet = .edit(player) } label: {
                        HStack {
                            Text(player.number).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 32)
                            Text(player.name.isEmpty ? "No name" : player.name)
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    let ids = offsets.map { team.activePlayers[$0].id }
                    update { $0.players.removeAll { ids.contains($0.id) } }
                }
                Button("Add player") { sheet = .add }
                Button("Paste a roster") { sheet = .paste }
            } header: {
                Text("Roster")
            } footer: {
                Text("Changes apply to new games. Games you have already started keep the roster they had.")
            }
            Section { Button("Delete team", role: .destructive) { isDeleting = true } }
        }
        .navigationTitle(team.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add:
                PlayerForm(title: "Add player") { player in update { $0.players.append(player) } }
            case .paste:
                PasteRosterForm { players in update { $0.players += players } }
            case .edit(let player):
                PlayerForm(title: "Edit player", player: player) { edited in
                    update { team in
                        if let index = team.players.firstIndex(where: { $0.id == edited.id }) {
                            team.players[index] = edited
                        }
                    }
                }
            }
        }
        .confirmationDialog("Delete \(team.name)?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete team", role: .destructive) {
                model.deleteTeam(teamID)
                dismiss()
            }
        } message: {
            Text("Games already played keep their stats.")
        }
    }

    private func update(_ change: (inout Team) -> Void) {
        guard var team = model.teams.first(where: { $0.id == teamID }) else { return }
        change(&team)
        model.saveTeam(team)
    }
}

/// Number and name for one player. An opponent can be just a number.
struct PlayerForm: View {
    let title: String
    let onSave: (Player) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var player: Player
    @FocusState private var isNumberFocused: Bool

    init(title: String, player: Player? = nil, onSave: @escaping (Player) -> Void) {
        self.title = title
        self.onSave = onSave
        _player = State(initialValue: player ?? Player(number: "", name: ""))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Number", text: $player.number)
                    .keyboardType(.numberPad)
                    .focused($isNumberFocused)
                    .accessibilityIdentifier("playerNumber")
                TextField("Name (optional)", text: $player.name)
                    .textInputAutocapitalization(.words)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        player.number = player.number.trimmed
                        player.name = player.name.trimmed
                        onSave(player)
                        dismiss()
                    }
                    .disabled(player.number.trimmed.isEmpty && player.name.trimmed.isEmpty)
                    .accessibilityIdentifier("savePlayer")
                }
            }
            .onAppear { isNumberFocused = true }
        }
        .presentationDetents([.medium])
    }
}

private struct PasteRosterForm: View {
    let onAdd: ([Player]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        let players = RosterParser.players(from: text)
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text).frame(minHeight: 200).accessibilityLabel("Roster")
                } footer: {
                    Text("One player per line, number first, like \"12 Jordan Lee\".")
                }
                if !players.isEmpty {
                    Section("Will be added") {
                        ForEach(players.indices, id: \.self) { index in
                            LabeledContent(
                                players[index].name.isEmpty ? "No name" : players[index].name,
                                value: players[index].number
                            )
                        }
                    }
                }
            }
            .navigationTitle("Paste a roster")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(players.count)") {
                        onAdd(players)
                        dismiss()
                    }
                    .disabled(players.isEmpty)
                }
            }
        }
    }
}
