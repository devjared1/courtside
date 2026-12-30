import StatKit
import SwiftUI

/// A file the user chose, already read, since the permission to open it does not last.
struct PickedFile: Identifiable {
    let id = UUID()
    let name: String
    let data: Data

    init(name: String, data: Data) {
        self.name = name
        self.data = data
    }

    init(_ url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        self.init(name: url.lastPathComponent, data: try Data(contentsOf: url))
    }
}

/// Shows what was found in a CSV of season totals, to check before it is added.
struct ImportScreen: View {
    let file: PickedFile
    let onImport: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ImportDraft?
    private let notes: [String]
    private let problem: String?
    private let season = Season.label(for: Date())

    init(file: PickedFile, team: Team, onImport: @escaping () -> Void) {
        self.file = file
        self.onImport = onImport
        do {
            let stats = try StatFile(data: file.data, teamName: team.name)
            _draft = State(initialValue: ImportDraft(file: stats, team: team))
            notes = stats.notes
            problem = nil
        } catch {
            _draft = State(initialValue: nil)
            notes = []
            problem = error.localizedDescription
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let draft = Binding($draft) {
                    form(draft)
                } else {
                    ContentUnavailableView(
                        "This file can't be imported", systemImage: "doc.questionmark", description: Text(problem ?? "")
                    )
                }
            }
            .navigationTitle("Import totals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", action: save)
                        .disabled(draft?.isReady != true)
                        .accessibilityIdentifier("confirmImport")
                }
            }
        }
    }

    private func form(_ draft: Binding<ImportDraft>) -> some View {
        let value = draft.wrappedValue
        let teamID = value.team.id
        let finished = SeasonStats(teamID: teamID, games: model.games, season: season).games.count
        let isRepeat = model.imports.contains { $0.teamID == teamID && $0.season == season && $0.fileName == file.name }
        return Form {
            Section {
                LabeledContent("Team", value: value.team.name)
                LabeledContent("Season", value: season)
                Stepper("Games: \(value.games)", value: draft.games, in: 0...200)
                    .accessibilityIdentifier("importGames")
                Stepper("Wins: \(value.wins)", value: draft.wins, in: 0...max(value.wins, value.games - value.losses))
                Stepper("Losses: \(value.losses)", value: draft.losses, in: 0...max(value.losses, value.games - value.wins))
            } header: {
                Text(file.name)
            } footer: {
                if value.games == 0 {
                    Text("Set how many games the file covers. It does not say.").foregroundStyle(.red)
                } else if value.games < value.fewestGames {
                    Text("A player in the file has \(value.fewestGames) games.").foregroundStyle(.red)
                } else if value.wins + value.losses > value.games {
                    Text("There are more wins and losses than games.").foregroundStyle(.red)
                } else {
                    Text("Wins and losses are optional and only count toward the record.")
                }
            }
            if isRepeat || finished > 0 || !notes.isEmpty {
                Section("Check first") {
                    if isRepeat {
                        note("You have already imported a file with this name. Importing it again counts its stats twice.")
                    }
                    if finished > 0 {
                        note(
                            "These totals are added to the \(finished) finished "
                                + (finished == 1 ? "game" : "games")
                                + " already in the app. The file should not include them."
                        )
                    }
                    ForEach(notes, id: \.self) { note($0) }
                }
            }
            Section {
                ForEach(draft.entries) { $entry in EntryRow(entry: $entry, draft: value) }
            } header: {
                Text("Players")
            } footer: {
                Text("New players are added to the roster.")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Label(text, systemImage: "info.circle").font(.subheadline)
    }

    private func save() {
        guard let draft, draft.isReady else { return }
        let result = draft.result(season: season, fileName: file.name)
        model.addImport(result.totals, newPlayers: result.newPlayers)
        dismiss()
        onImport()
    }
}

/// One player in the file and who they are on the roster.
private struct EntryRow: View {
    @Binding var entry: ImportDraft.Entry
    let draft: ImportDraft

    var body: some View {
        let row = entry.row
        let title = [row.number, row.name].filter { !$0.isEmpty }.joined(separator: " ")
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text("\(row.line.points) PTS · \(row.line.rebounds) REB · \(row.line.assists) AST · \(games)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Picker("Add to", selection: $entry.target) {
                Text("New player").tag(ImportDraft.Target.newPlayer)
                Text("Don't import").tag(ImportDraft.Target.skip)
                ForEach(draft.team.activePlayers) { player in
                    Text([player.number, player.name].filter { !$0.isEmpty }.joined(separator: " "))
                        .tag(ImportDraft.Target.player(player.id))
                }
            }
            // Only when the file has no games played column.
            if row.gamesPlayed == nil, draft.games > 0, entry.target != .skip, row.line != StatLine() {
                Stepper(
                    "Games played: \(draft.gamesPlayed(entry))",
                    value: Binding(get: { draft.gamesPlayed(entry) }, set: { entry.games = $0 }), in: 1...draft.games
                )
            }
        }
        .padding(.vertical, 2)
    }

    private var games: String {
        let count = draft.gamesPlayed(entry)
        return count == 1 ? "1 game" : "\(count) games"
    }
}
