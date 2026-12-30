import StatKit
import SwiftUI

/// Shares this game with a second phone, or shows how an existing connection is doing.
struct SecondTrackerScreen: View {
    let gameID: UUID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let pairing = model.sync.pairing, pairing.gameID == gameID {
                    paired(pairing)
                } else {
                    Section {
                        Button("Share this game") { model.sync.host(gameID) }
                            .accessibilityIdentifier("shareGame")
                    } footer: {
                        Text("""
                            A second person can track the other team on their own phone. The phones connect \
                            directly to each other, so no internet is needed, but both need Wi-Fi turned on.
                            """)
                    }
                }
            }
            .navigationTitle("Second tracker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private func paired(_ pairing: GameSync.Pairing) -> some View {
        if pairing.role == .host {
            Section {
                Text(pairing.code)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .kerning(6)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(pairing.code.map(String.init).joined(separator: " "))
            } header: {
                Text("Game code")
            } footer: {
                Text("On the other phone, open Courtside, tap Join on the Games tab, pick this game and enter the code.")
            }
        }
        Section {
            SyncStatusRow(game: model.game(gameID))
            if case .failed = model.sync.status {
                Button("Try again") { model.sync.tryAgain() }
            }
            Button(pairing.role == .host ? "Stop sharing" : "Disconnect", role: .destructive) { model.sync.stop() }
        } footer: {
            Text("""
                If the phones lose touch, both keep recording and catch up when they reconnect. Keep the app open on \
                both phones after the game until you see the final score on each.
                """)
        }
    }
}

struct SyncStatusRow: View {
    let game: Game?

    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.sync.status {
        case .off: EmptyView()
        case .waiting: working("Waiting for the second phone")
        case .searching: working("Looking for the other phone")
        case .connecting: working("Connecting")
        case .connected(let side):
            Label {
                Text("Connected. The other phone is tracking \(game?.team(side).name ?? "this game").")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .failed(let message):
            Label {
                Text(message)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    private func working(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text)
        }
    }
}
