import Foundation

public enum CSV {
    /// Every player, team line and total for each part of the game, one row each, so a spreadsheet
    /// can filter by team or period.
    public static func boxScore(_ game: Game) -> String {
        var rows = [["Team", "Period", "No", "Player"] + lineHeader]
        for side in Side.allCases where side == .us || game.hasStats(for: side) {
            for scope in StatScope.all(for: game) {
                let box = BoxScore(game: game, side: side, scope: scope)
                let lead = [box.teamName, scope.label(format: game.info.format)]
                for row in box.rows {
                    rows.append(lead + [row.player.number, row.player.displayName] + fields(row.line))
                }
                if let teamLine = box.teamLine { rows.append(lead + ["", "Team"] + fields(teamLine)) }
                rows.append(lead + ["", "Total"] + fields(box.total))
            }
        }
        return text(rows)
    }

    /// Every stat in the order it was recorded.
    public static func playByPlay(_ game: Game, timeZone: TimeZone = .current) -> String {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.timeZone = timeZone
        time.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var rows = [["Period", "Time", "Team", "No", "Player", "Stat", "Points"]]
        for event in game.liveEvents {
            let team = game.team(event.side)
            let player = team.player(event.playerID)
            rows.append([
                game.info.format.label(for: event.period), time.string(from: event.recordedAt), team.name,
                player?.number ?? "", player?.displayName ?? "Team", event.kind.label, String(event.kind.points),
            ])
        }
        return text(rows)
    }

    public static func season(_ stats: SeasonStats) -> String {
        let averages: [(String, KeyPath<StatLine, Int>)] = [
            ("PPG", \.points), ("RPG", \.rebounds), ("APG", \.assists), ("SPG", \.steals), ("TOPG", \.turnovers),
        ]
        let percents: [(String, KeyPath<StatLine, Double?>)] = [
            ("2P%", \.twoPercent), ("3P%", \.threePercent), ("FG%", \.fieldGoalPercent), ("FT%", \.freeThrowPercent),
        ]
        func row(_ number: String, _ name: String, _ games: Int, _ line: StatLine) -> [String] {
            [number, name, String(games)] + fields(line)
                + averages.map { games == 0 ? "" : decimal(Double(line[keyPath: $0.1]) / Double(games)) }
                + percents.map { line[keyPath: $0.1].map(decimal) ?? "" }
        }
        var rows = [["No", "Player", "GP"] + lineHeader + averages.map { $0.0 } + percents.map { $0.0 }]
        rows += stats.rows.map { row($0.player.number, $0.player.displayName, $0.gamesPlayed, $0.line) }
        rows.append(row("", "Total", stats.games.count, stats.total))
        return text(rows)
    }

    static let lineHeader = [
        "PTS", "2PM", "2PA", "3PM", "3PA", "FGM", "FGA", "FTM", "FTA",
        "OREB", "DREB", "REB", "AST", "STL", "TOV", "PF",
    ]

    static func fields(_ line: StatLine) -> [String] {
        [
            line.points, line.twoMade, line.twoAttempts, line.threeMade, line.threeAttempts,
            line.fieldGoalsMade, line.fieldGoalAttempts, line.freeThrowsMade, line.freeThrowAttempts,
            line.offensiveRebounds, line.defensiveRebounds, line.rebounds,
            line.assists, line.steals, line.turnovers, line.fouls,
        ].map(String.init)
    }

    private static func decimal(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Starts with a byte order mark, or Excel garbles accented names.
    static func text(_ rows: [[String]]) -> String {
        "\u{FEFF}" + rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
