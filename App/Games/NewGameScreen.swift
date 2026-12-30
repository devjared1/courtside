import StatKit
import SwiftUI

struct NewGameScreen: View {
    let onStart: (UUID) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Nil means a new team, named in `newTeamName`.
    @State private var myTeamID: UUID?
    @State private var newTeamName = ""
    @State private var opponentName = ""
    @State private var date = Date()
    @State private var location = ""
    @State private var format = GameFormat.quarters

    var body: some View {
        NavigationStack {
            Form {
                Section("Your team") {
                    if !model.myTeams.isEmpty {
                        Picker("Team", selection: $myTeamID) {
                            ForEach(model.myTeams) { Text($0.name).tag(Optional($0.id)) }
                            Text("New team").tag(UUID?.none)
                        }
                    }
                    if myTeamID == nil { TextField("Team name", text: $newTeamName) }
                }
                Section {
                    HStack {
                        TextField("Opponent name", text: $opponentName).accessibilityIdentifier("opponentName")
                        if !model.opponents.isEmpty {
                            Menu("Choose") {
                                ForEach(model.opponents) { team in Button(team.name) { opponentName = team.name } }
                            }
                        }
                    }
                } header: {
                    Text("Opponent")
                } footer: {
                    Text("A team you have played before keeps its roster.")
                }
                Section("Details") {
                    DatePicker("Date", selection: $date)
                    TextField("Location (optional)", text: $location)
                    Picker("Played in", selection: $format) {
                        Text("Quarters").tag(GameFormat.quarters)
                        Text("Halves").tag(GameFormat.halves)
                    }
                }
            }
            .navigationTitle("New game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start", action: start).disabled(!isReady).accessibilityIdentifier("startGame")
                }
            }
            .onAppear {
                // Whoever played last is the likeliest pick.
                let recent = model.games.lazy.map(\.us.teamID).first { id in model.myTeams.contains { $0.id == id } }
                myTeamID = recent ?? model.myTeams.first?.id
            }
        }
    }

    private var isReady: Bool {
        !opponentName.trimmed.isEmpty && (myTeamID != nil || !newTeamName.trimmed.isEmpty)
    }

    private func start() {
        let us = model.myTeams.first { $0.id == myTeamID } ?? newTeam(newTeamName, isMine: true)
        let them = model.opponents.first {
            $0.name.localizedCaseInsensitiveCompare(opponentName.trimmed) == .orderedSame
        } ?? newTeam(opponentName, isMine: false)
        let game = Game(
            info: GameInfo(date: date, location: location.trimmed, format: format),
            us: GameTeam(us), them: GameTeam(them)
        )
        model.addGame(game)
        dismiss()
        onStart(game.id)
    }

    private func newTeam(_ name: String, isMine: Bool) -> Team {
        let team = Team(name: name.trimmed, isMine: isMine)
        model.saveTeam(team)
        return team
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
