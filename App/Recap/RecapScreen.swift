import StatKit
import SwiftUI

/// A finished game, from the Games tab.
struct RecapScreen: View {
    let gameID: UUID
    let onReopen: () -> Void

    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case plays, secondTracker
        var id: Self { self }
    }

    var body: some View {
        if let game = model.game(gameID) {
            GameStatsView(game: game, scope: .game)
                .navigationTitle(game.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        ExportMenu(game: game)
                        Menu {
                            Button { sheet = .plays } label: { Label("Edit plays", systemImage: "list.bullet") }
                            Button { sheet = .secondTracker } label: {
                                Label("Second tracker", systemImage: "antenna.radiowaves.left.and.right")
                            }
                            Button {
                                model.change(gameID) { $0.setFinal(false) }
                                onReopen()
                            } label: {
                                Label("Reopen game", systemImage: "arrow.uturn.backward")
                            }
                        } label: {
                            Label("More", systemImage: "ellipsis.circle")
                        }
                    }
                }
                .sheet(item: $sheet) { sheet in
                    switch sheet {
                    case .plays: PlayLogScreen(gameID: gameID)
                    case .secondTracker: SecondTrackerScreen(gameID: gameID)
                    }
                }
        } else {
            ContentUnavailableView("This game was deleted", systemImage: "trash")
        }
    }
}

/// The same stats over a game in progress: at halftime, or whenever asked for.
struct RecapSheet: View {
    let gameID: UUID
    let scope: StatScope

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let game = model.game(gameID) {
                GameStatsView(game: game, scope: scope)
                    .navigationTitle(scope == .game ? "Game stats" : "Halftime")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { ExportMenu(game: game) }
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
            }
        }
    }
}

private struct ExportMenu: View {
    let game: Game

    var body: some View {
        // The plain .iso8601 style is in GMT, which would put an evening game on the next day.
        let day = game.info.date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        Menu {
            ShareCSVButton(
                title: "Box score (CSV)",
                file: CSVFile(name: "\(game.title) \(day) box score") { [game] in CSV.boxScore(game) }
            )
            ShareCSVButton(
                title: "Play by play (CSV)",
                file: CSVFile(name: "\(game.title) \(day) plays") { [game] in CSV.playByPlay(game) }
            )
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
    }
}

/// Line score, team comparison, leaders and both box scores, for the whole game or any part of it.
private struct GameStatsView: View {
    let game: Game
    @State var scope: StatScope

    var body: some View {
        let us = BoxScore(game: game, side: .us, scope: scope)
        let them = BoxScore(game: game, side: .them, scope: scope)
        // Judged on the whole game, so the layout does not jump between periods.
        let hasOpponent = game.hasStats(for: .them)
        ScrollView {
            VStack(spacing: 16) {
                LineScore(game: game)
                Picker("Show", selection: $scope) {
                    ForEach(StatScope.all(for: game), id: \.self) { Text($0.label(format: game.info.format)).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("scopePicker")
                if hasOpponent { Comparison(us: us, them: them) }
                if !us.leaders.isEmpty || !them.leaders.isEmpty {
                    HStack(alignment: .top, spacing: 16) {
                        Leaders(box: us)
                        if !them.leaders.isEmpty { Leaders(box: them) }
                    }
                }
                Panel(title: us.teamName) { StatTable(us) }
                if hasOpponent { Panel(title: them.teamName) { StatTable(them) } }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }
}

private struct LineScore: View {
    let game: Game

    var body: some View {
        Panel {
            Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    ForEach(game.periods, id: \.self) { Text(game.info.format.label(for: $0)) }
                    Text("Total")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                ForEach(Side.allCases, id: \.self) { side in
                    GridRow {
                        Text(game.team(side).name)
                            .font(.headline)
                            .foregroundStyle(side.color)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(game.periods, id: \.self) { period in
                            Text(game.hasPlayed(period) ? "\(game.points(side, in: .period(period)))" : "–")
                        }
                        Text("\(game.points(side))").font(.title2.bold())
                    }
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }
}

private struct Comparison: View {
    let us: BoxScore
    let them: BoxScore

    var body: some View {
        Panel(title: "Team stats") {
            Grid(verticalSpacing: 8) {
                GridRow {
                    Text(us.teamName).foregroundStyle(Side.us.color)
                    Color.clear.frame(width: 1, height: 1)
                    Text(them.teamName).foregroundStyle(Side.them.color)
                }
                .font(.subheadline.weight(.semibold))
                shots("2-pointers", \.twoMade, \.twoAttempts, \.twoPercent)
                shots("3-pointers", \.threeMade, \.threeAttempts, \.threePercent)
                shots("Field goals", \.fieldGoalsMade, \.fieldGoalAttempts, \.fieldGoalPercent)
                shots("Free throws", \.freeThrowsMade, \.freeThrowAttempts, \.freeThrowPercent)
                count("Off. rebounds", \.offensiveRebounds)
                count("Def. rebounds", \.defensiveRebounds)
                count("Assists", \.assists)
                count("Steals", \.steals)
                count("Blocks", \.blocks)
                count("Turnovers", \.turnovers)
                count("Fouls", \.fouls)
            }
            .monospacedDigit()
        }
    }

    private func shots(
        _ title: String, _ made: KeyPath<StatLine, Int>, _ attempts: KeyPath<StatLine, Int>,
        _ percent: KeyPath<StatLine, Double?>
    ) -> some View {
        func text(_ line: StatLine) -> String {
            "\(line[keyPath: made])-\(line[keyPath: attempts])  \(line[keyPath: percent].percentText)"
        }
        return row(title, text(us.total), text(them.total))
    }

    private func count(_ title: String, _ value: KeyPath<StatLine, Int>) -> some View {
        row(title, "\(us.total[keyPath: value])", "\(them.total[keyPath: value])")
    }

    private func row(_ title: String, _ ours: String, _ theirs: String) -> some View {
        GridRow {
            Text(ours).frame(maxWidth: .infinity)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(theirs).frame(maxWidth: .infinity)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private struct Leaders: View {
    let box: BoxScore

    var body: some View {
        Panel(title: "\(box.teamName) leaders") {
            ForEach(box.leaders, id: \.category) { leader in
                HStack {
                    VStack(alignment: .leading) {
                        Text(leader.category).font(.caption).foregroundStyle(.secondary)
                        Text(leader.player.displayName).lineLimit(1)
                    }
                    Spacer()
                    Text("\(leader.value)").font(.title3.bold()).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
