import PeerSync
import StatKit
import SwiftUI

/// Finds a game another phone is sharing and joins it as the second tracker.
struct JoinGameScreen: View {
    let onJoin: (UUID) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: NearbyGame?
    @State private var code = ""

    var body: some View {
        NavigationStack {
            List {
                if let chosen { enterCode(chosen) } else { nearbyGames }
            }
            .navigationTitle("Join a game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear { model.sync.listGames(true) }
        .onDisappear {
            model.sync.listGames(false)
            model.sync.cancelJoin()
        }
        .onChange(of: hasJoined) { _, hasJoined in
            guard hasJoined, let chosen else { return }
            dismiss()
            onJoin(chosen.id)
        }
    }

    /// Connected, and the game itself has arrived.
    private var hasJoined: Bool {
        guard let chosen, model.sync.pairing?.gameID == chosen.id, model.sync.isConnected else { return false }
        return model.game(chosen.id) != nil
    }

    private var nearbyGames: some View {
        Section {
            ForEach(model.sync.nearby) { game in
                Button(game.title) { chosen = game }
            }
            if let problem = model.sync.searchProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
            } else if model.sync.nearby.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking for games nearby")
                }
            }
        } footer: {
            Text("On the phone that started the game, open the game's ••• menu, tap Second tracker, then Share this game.")
        }
    }

    @ViewBuilder
    private func enterCode(_ game: NearbyGame) -> some View {
        let isJoining = model.sync.pairing?.gameID == game.id
        Section {
            TextField("Six digit code", text: $code)
                .keyboardType(.numberPad)
                .font(.title2)
                .monospacedDigit()
            Button("Join") {
                // The usual reason to join. It can be switched during the game.
                model.setTrackedSide(.them, for: game.id)
                model.sync.join(game, code: code.trimmed)
            }
            .disabled(code.trimmed.count != 6)
        } header: {
            Text(game.title)
        } footer: {
            Text("The code is on the other phone's Second tracker screen.")
        }
        if isJoining { Section { SyncStatusRow(game: model.game(game.id)) } }
    }
}
