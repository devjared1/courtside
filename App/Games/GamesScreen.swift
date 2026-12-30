import StatKit
import SwiftUI

struct GamesScreen: View {
    private enum Route: Hashable {
        case live(UUID)
        case recap(UUID)
    }

    @Environment(AppModel.self) private var model
    @State private var path: [Route] = []
    @State private var isAdding = false
    @State private var isJoining = false
    @State private var deleting: Game?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.games.isEmpty { empty } else { list }
            }
            .navigationTitle("Games")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Join") { isJoining = true }.accessibilityIdentifier("joinGame")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isAdding = true } label: { Label("New game", systemImage: "plus") }
                        .accessibilityIdentifier("newGame")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .live(let id): LiveGameScreen(gameID: id) { path = [.recap(id)] }
                case .recap(let id): RecapScreen(gameID: id) { path = [.live(id)] }
                }
            }
        }
        .sheet(isPresented: $isAdding) { NewGameScreen { path = [.live($0)] } }
        .sheet(isPresented: $isJoining) { JoinGameScreen { path = [.live($0)] } }
        .alert("Delete this game?", isPresented: isConfirmingDelete, presenting: deleting) { game in
            Button("Delete", role: .destructive) { model.deleteGame(game.id) }
            Button("Cancel", role: .cancel) {}
        } message: { game in
            Text("\(game.title) and its stats will be removed from this phone. This can't be undone.")
        }
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No games yet", systemImage: "basketball")
        } description: {
            Text("Start a game to track it, or join one that another phone is sharing.")
        } actions: {
            Button("New game") { isAdding = true }.buttonStyle(.borderedProminent)
        }
    }

    private var list: some View {
        let live = model.games.filter { !$0.info.isFinal }
        let final = model.games.filter(\.info.isFinal)
        return List {
            if !live.isEmpty { Section("In progress") { rows(live) } }
            if !final.isEmpty { Section("Final") { rows(final) } }
        }
    }

    private func rows(_ games: [Game]) -> some View {
        ForEach(games) { game in
            NavigationLink(value: game.info.isFinal ? Route.recap(game.id) : Route.live(game.id)) {
                GameRow(game: game)
            }
            .swipeActions {
                // Not the destructive role: that would remove the row before the user confirms.
                Button("Delete") { deleting = game }.tint(.red)
            }
        }
    }
}

private struct GameRow: View {
    let game: Game

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title).font(.headline)
                HStack(spacing: 4) {
                    Text(game.info.date, format: .dateTime.weekday().month().day())
                    if !game.info.location.isEmpty { Text("· \(game.info.location)") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(game.points(.us))–\(game.points(.them))").font(.title3.bold()).monospacedDigit()
                if !game.info.isFinal {
                    Text(game.periodLabel).font(.subheadline).foregroundStyle(.secondary)
                } else if let result = SeasonStats.result(of: game, for: game.us.teamID) {
                    Text(result.rawValue)
                        .font(.subheadline.bold())
                        .foregroundStyle(result == .win ? .green : .secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
