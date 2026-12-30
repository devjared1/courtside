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
            ("PPG", \.points), ("RPG", \.rebounds), ("APG", \.assists), ("SPG", \.steals),
            ("BPG", \.blocks), ("TOPG", \.turnovers),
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
        rows.append(row("", "Total", stats.gamesPlayed, stats.total))
        return text(rows)
    }

    static let lineHeader = [
        "PTS", "2PM", "2PA", "3PM", "3PA", "FGM", "FGA", "FTM", "FTA",
        "OREB", "DREB", "REB", "AST", "STL", "BLK", "TOV", "PF",
    ]

    static func fields(_ line: StatLine) -> [String] {
        [
            line.points, line.twoMade, line.twoAttempts, line.threeMade, line.threeAttempts,
            line.fieldGoalsMade, line.fieldGoalAttempts, line.freeThrowsMade, line.freeThrowAttempts,
            line.offensiveRebounds, line.defensiveRebounds, line.rebounds,
            line.assists, line.steals, line.blocks, line.turnovers, line.fouls,
        ].map(String.init)
    }

    private static func decimal(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Starts with a byte order mark, or Excel garbles accented names.
    static func text(_ rows: [[String]]) -> String {
        "\u{FEFF}" + rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// The rows of a CSV, whether it is separated by commas, semicolons or tabs. Blank rows are left out.
    static func records(_ text: String) -> [[String]] {
        let text = String(text.unicodeScalars.drop { $0 == "\u{FEFF}" })
        let separators: [Character] = [",", ";", "\t"]
        // Whichever one the file uses most.
        let counts = separators.map { separator in text.reduce(0) { $1 == separator ? $0 + 1 : $0 } }
        let separator = zip(separators, counts).max { $0.1 < $1.1 }?.0 ?? ","

        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var isQuoted = false
        func endRecord() {
            record.append(field)
            if record.contains(where: { !$0.allSatisfy(\.isWhitespace) }) { records.append(record) }
            record = []
            field = ""
        }

        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if isQuoted {
                if character != "\"" {
                    field.append(character)
                } else if index < text.endIndex, text[index] == "\"" {
                    field.append(character)
                    index = text.index(after: index)
                } else {
                    isQuoted = false
                }
            } else if character == "\"", field.allSatisfy(\.isWhitespace) {
                field = ""
                isQuoted = true
            } else if character == separator {
                record.append(field)
                field = ""
            } else if character.isNewline {
                endRecord()
            } else {
                field.append(character)
            }
        }
        endRecord()
        return records
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
