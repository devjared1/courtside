import Foundation

/// Stat totals read from a CSV somebody else's program made: one row per player, or one per player and
/// game. Columns are found by name, in any order.
public struct StatFile: Sendable {
    public struct Row: Identifiable, Hashable, Sendable {
        public let id: Int
        public var number: String
        public var name: String
        /// Nil when the file does not say.
        public var gamesPlayed: Int?
        public var line: StatLine
    }

    public enum Problem: LocalizedError, Equatable {
        case notText
        case noHeader
        case noPlayers
        case otherTeams([String])
        case badValues([String])

        public var errorDescription: String? {
            switch self {
            case .notText:
                return "This is not a CSV file. If it is a spreadsheet, export it as CSV first."
            case .noHeader:
                return "No column names were found. The file needs a row with names like Player, 2PM, 2PA and AST."
            case .noPlayers:
                return "There are no players in this file."
            case .otherTeams(let names):
                return "This file has stats for \(names.joined(separator: ", ")), but not for this team."
            case .badValues(let values):
                let more = values.count > 6 ? "\nand \(values.count - 6) more" : ""
                return "Nothing was imported. Fix these in the file and try again:\n"
                    + values.prefix(6).joined(separator: "\n") + more
            }
        }
    }

    public let rows: [Row]
    /// How many games the file covers. Nil when it does not say.
    public let games: Int?
    /// What the user should know before importing.
    public let notes: [String]

    public init(data: Data, teamName: String) throws {
        guard let text = StatFile.text(data) else { throw Problem.notText }
        var records = CSV.records(text)
        // Some programs put a title or the team name above the column names.
        guard let start = records.prefix(20).firstIndex(where: { Columns($0).isHeader }) else { throw Problem.noHeader }
        let columns = Columns(records[start])
        records.removeFirst(start + 1)

        var notes: [String] = []
        records = try StatFile.onlyWanted(records, columns, teamName: teamName)

        var badValues: [String] = []
        var pointsOff: [String] = []
        var skipped: [String] = []
        var rows: [Row] = []
        var positions: [String: Int] = [:]
        var hasRepeats = false
        var withoutAttempts: Set<String> = []
        var gameNames: Set<String> = []

        for record in records {
            let (number, name) = StatFile.player(record, columns)
            if number.isEmpty && name.isEmpty {
                var reader = Reader(columns: columns, record: record, who: "")
                if reader.line() != StatLine() { skipped.append("one without a player") }
                continue
            }
            if number.isEmpty, ["total", "totals", "team", "team total", "team totals", "opponent", "opponents"]
                .contains(name.lowercased()) {
                skipped.append(name)
                continue
            }
            var reader = Reader(columns: columns, record: record, who: name.isEmpty ? "#\(number)" : name)
            let line = reader.line()
            let gamesPlayed = reader.count(.gamesPlayed, blank: nil)
            let points = reader.count(.points, blank: nil)
            badValues += reader.problems
            withoutAttempts.formUnion(reader.withoutAttempts)
            if let points, points != line.points {
                pointsOff.append("\(reader.who) (file \(points), shots \(line.points))")
            }

            let game = [.game, .date, .opponent].compactMap { columns.text($0, record) }.joined(separator: "|")
            if line != StatLine() { gameNames.insert(game) }

            let key = "\(number)|\(name.lowercased())"
            if let index = positions[key] {
                // One row per game: add them up.
                hasRepeats = true
                let before = rows[index]
                rows[index].line = before.line + line
                rows[index].gamesPlayed = (before.gamesPlayed ?? StatFile.appearances(before.line))
                    + (gamesPlayed ?? StatFile.appearances(line))
            } else {
                positions[key] = rows.count
                rows.append(Row(id: rows.count, number: number, name: name, gamesPlayed: gamesPlayed, line: line))
            }
        }
        if !badValues.isEmpty { throw Problem.badValues(badValues) }
        guard !rows.isEmpty else { throw Problem.noPlayers }

        if hasRepeats {
            for index in rows.indices where rows[index].gamesPlayed == nil {
                rows[index].gamesPlayed = StatFile.appearances(rows[index].line)
            }
            notes.append("Some players are on more than one row. Their rows were added together.")
        }
        let mostGames = rows.compactMap(\.gamesPlayed).max()
        games = hasRepeats ? max(mostGames ?? 0, gameNames.count) : mostGames.flatMap { $0 > 0 ? $0 : nil }

        notes += columns.notes
        if !withoutAttempts.isEmpty {
            notes.append(
                "No attempts in the file for \(withoutAttempts.sorted().joined(separator: ", ")), "
                    + "so every one counts as made and the percentage will be too high."
            )
        }
        if !pointsOff.isEmpty {
            notes.append(
                "Points are counted from made shots, which does not match the points in the file for "
                    + pointsOff.joined(separator: ", ") + "."
            )
        }
        if !skipped.isEmpty { notes.append("Rows left out: \(skipped.joined(separator: ", ")).") }
        self.rows = rows
        self.notes = notes
    }

    private static func appearances(_ line: StatLine) -> Int { line == StatLine() ? 0 : 1 }

    /// Excel's older formats are not UTF-8.
    private static func text(_ data: Data) -> String? {
        // A zip, which is what an .xlsx is, or anything else that is not text.
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return nil }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if data.contains(0) { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }

    /// Leaves out other teams, and the quarters of a box score that also has whole game rows, which
    /// would otherwise count everything twice.
    private static func onlyWanted(_ all: [[String]], _ columns: Columns, teamName: String) throws -> [[String]] {
        var records = all
        let isWholeGame = { (record: [String]) in columns.text(.period, record)?.lowercased() == "game" }
        if records.contains(where: isWholeGame) { records = records.filter(isWholeGame) }

        let teams = Set(records.compactMap { columns.text(.team, $0) }.filter { !$0.isEmpty })
        guard teams.count > 1 else { return records }
        records = records.filter {
            columns.text(.team, $0)?.localizedCaseInsensitiveCompare(teamName) == .orderedSame
        }
        if records.isEmpty { throw Problem.otherTeams(teams.sorted()) }
        return records
    }

    private static func player(_ record: [String], _ columns: Columns) -> (number: String, name: String) {
        var name = columns.text(.name, record) ?? ""
        if name.isEmpty {
            name = [.firstName, .lastName].compactMap { columns.text($0, record) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        guard var number = columns.text(.number, record) else {
            // No column for it, so it may be in front of the name: "12 Jordan Lee".
            let player = RosterParser.players(from: name).first
            return (player?.number ?? "", player?.name ?? "")
        }
        if number.hasPrefix("#") { number.removeFirst() }
        return (number, name)
    }
}

// MARK: - Columns

private enum Column: String, CaseIterable {
    case number, name, firstName, lastName, team, period, game, date, opponent, gamesPlayed, points
    case twoMade, twoAttempts, twoMissed
    case threeMade, threeAttempts, threeMissed
    case fieldGoalsMade, fieldGoalAttempts, fieldGoalsMissed
    case freeThrowsMade, freeThrowAttempts, freeThrowsMissed
    case offensiveRebounds, defensiveRebounds, rebounds
    case assists, steals, blocks, turnovers, fouls

    /// The names it goes by, as `Columns.simplified` writes them. A shot column without "made" in its
    /// name holds makes, or makes and attempts together as "5-10".
    var names: Set<String> {
        switch self {
        case .number: return ["no", "number", "num", "jersey", "jerseyno", "jerseynumber"]
        case .name: return ["player", "name", "playername", "fullname", "athlete", "athletename"]
        case .firstName: return ["first", "firstname"]
        case .lastName: return ["last", "lastname"]
        case .team: return ["team", "teamname"]
        case .period: return ["period", "quarter", "half"]
        case .game: return ["game", "gameid"]
        case .date: return ["date", "gamedate"]
        case .opponent: return ["opponent", "opp", "vs"]
        case .gamesPlayed: return ["gp", "g", "games", "gamesplayed"]
        case .points: return ["pts", "points", "totalpoints", "totalpts"]
        case .twoMade: return ["2ptm", "2pm", "2fgm", "2ptfgm", "2pt", "2p", "2fg", "2ptfg"]
        case .twoAttempts: return ["2pta", "2pa", "2fga", "2ptfga"]
        case .twoMissed: return ["2ptx", "2px", "2fgx", "2ptfgx"]
        case .threeMade: return ["3ptm", "3pm", "3fgm", "3ptfgm", "3pt", "3p", "3fg", "3ptfg"]
        case .threeAttempts: return ["3pta", "3pa", "3fga", "3ptfga"]
        case .threeMissed: return ["3ptx", "3px", "3fgx", "3ptfgx"]
        case .fieldGoalsMade: return ["fgm", "fg", "shotsm"]
        case .fieldGoalAttempts: return ["fga", "shotsa"]
        case .fieldGoalsMissed: return ["fgx", "shotsx"]
        case .freeThrowsMade: return ["ftm", "ft"]
        case .freeThrowAttempts: return ["fta"]
        case .freeThrowsMissed: return ["ftx"]
        case .offensiveRebounds:
            return ["oreb", "or", "orb", "offreb", "offrebound", "offrebounds", "offensiverebound", "offensiverebounds"]
        case .defensiveRebounds:
            return ["dreb", "dr", "drb", "defreb", "defrebound", "defrebounds", "defensiverebound", "defensiverebounds"]
        case .rebounds: return ["reb", "rebs", "trb", "totreb", "rebound", "rebounds", "totalrebounds"]
        case .assists: return ["ast", "assist", "assists"]
        case .steals: return ["stl", "steal", "steals"]
        case .blocks: return ["blk", "blks", "bs", "block", "blocks", "blocksblk", "blockedshots"]
        case .turnovers: return ["to", "tov", "tos", "turnover", "turnovers"]
        case .fouls: return ["pf", "foul", "fouls", "personalfouls"]
        }
    }
}

private struct Columns {
    private var positions: [Column: Int] = [:]
    private var unused: [String] = []

    init(_ header: [String]) {
        for (index, title) in header.enumerated() {
            let name = Columns.simplified(title)
            if let column = Column.allCases.first(where: { $0.names.contains(name) }), positions[column] == nil {
                positions[column] = index
            } else if !title.trimmingCharacters(in: .whitespaces).isEmpty, !Columns.isRate(title) {
                unused.append(title.trimmingCharacters(in: .whitespaces))
            }
        }
    }

    func has(_ column: Column) -> Bool { positions[column] != nil }

    /// Trimmed. Nil when the file has no such column.
    func text(_ column: Column, _ record: [String]) -> String? {
        guard let index = positions[column] else { return nil }
        return index < record.count ? record[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    var isHeader: Bool {
        let players: [Column] = [.number, .name, .firstName, .lastName]
        let stats: [Column] = [
            .points, .twoMade, .threeMade, .fieldGoalsMade, .freeThrowsMade,
            .offensiveRebounds, .defensiveRebounds, .rebounds, .assists, .steals, .blocks, .turnovers, .fouls,
        ]
        return players.contains(where: has) && stats.contains(where: has)
    }

    /// Stats the file does not have, or has only in part.
    var notes: [String] {
        var notes: [String] = []
        func missing(_ stats: [(String, [Column])]) -> [String] {
            stats.filter { !$0.1.contains(where: has) }.map { $0.0 }
        }
        let absent = missing([
            ("2-pointers", [.twoMade, .fieldGoalsMade]), ("3-pointers", [.threeMade]), ("free throws", [.freeThrowsMade]),
            ("rebounds", [.offensiveRebounds, .defensiveRebounds, .rebounds]), ("assists", [.assists]),
            ("steals", [.steals]), ("blocks", [.blocks]), ("turnovers", [.turnovers]), ("fouls", [.fouls]),
        ])
        if !absent.isEmpty { notes.append("Not in the file, so counted as 0: \(absent.joined(separator: ", ")).") }
        if !has(.threeMade), !has(.twoMade), has(.fieldGoalsMade) {
            notes.append("All field goals were read as 2-pointers.")
        }
        if has(.rebounds), !has(.offensiveRebounds), !has(.defensiveRebounds) {
            notes.append("Rebounds are not split into offensive and defensive, so they only show in the total.")
        }
        if !unused.isEmpty { notes.append("Columns not used: \(unused.joined(separator: ", ")).") }
        return notes
    }

    /// Percentages and averages. The app works these out itself.
    private static func isRate(_ title: String) -> Bool {
        let title = title.lowercased()
        return title.contains("%") || title.contains("pct") || title.contains("percent") || title.contains("avg")
            || title.contains("average") || title.contains("per game") || title.hasSuffix("pg")
    }

    /// "3-Point FG Made", "three_point_made" and "3PTM" become the same short name.
    private static func simplified(_ title: String) -> String {
        if title.trimmingCharacters(in: .whitespaces) == "#" { return "no" }
        // Or "2P%" would pass for 2-pointers.
        if isRate(title) { return "" }
        var name = title.lowercased().filter { $0.isLetter || $0.isNumber }
        let shorter = [
            ("three", "3"), ("two", "2"),
            ("3pointers", "3pt"), ("3pointer", "3pt"), ("3points", "3pt"), ("3point", "3pt"), ("3pts", "3pt"),
            ("2pointers", "2pt"), ("2pointer", "2pt"), ("2points", "2pt"), ("2point", "2pt"), ("2pts", "2pt"),
            ("freethrows", "ft"), ("freethrow", "ft"), ("fieldgoals", "fg"), ("fieldgoal", "fg"),
            ("attempted", "a"), ("attempts", "a"), ("attempt", "a"), ("made", "m"),
            ("missed", "x"), ("misses", "x"), ("miss", "x"),
        ]
        for (long, short) in shorter { name = name.replacingOccurrences(of: long, with: short) }
        return name
    }
}

// MARK: - Values

/// Reads one row, collecting what is wrong with it.
private struct Reader {
    let columns: Columns
    let record: [String]
    let who: String
    var problems: [String] = []
    var withoutAttempts: Set<String> = []

    init(columns: Columns, record: [String], who: String) {
        self.columns = columns
        self.record = record
        self.who = who
    }

    mutating func line() -> StatLine {
        var line = StatLine()
        let threes = shots("3-pointers", .threeMade, .threeAttempts, .threeMissed) ?? (0, 0)
        (line.threeMade, line.threeAttempts) = threes
        (line.freeThrowsMade, line.freeThrowAttempts) =
            shots("free throws", .freeThrowsMade, .freeThrowAttempts, .freeThrowsMissed) ?? (0, 0)

        if let twos = shots("2-pointers", .twoMade, .twoAttempts, .twoMissed) {
            (line.twoMade, line.twoAttempts) = twos
        } else if let all = shots("field goals", .fieldGoalsMade, .fieldGoalAttempts, .fieldGoalsMissed) {
            // Field goals include the threes.
            let twos = (made: all.made - threes.made, attempts: all.attempts - threes.attempts)
            if twos.made < 0 || twos.attempts < twos.made {
                problems.append("\(who): field goals and 3-pointers do not add up")
            } else {
                (line.twoMade, line.twoAttempts) = twos
            }
        }

        let offensive = count(.offensiveRebounds)
        let defensive = count(.defensiveRebounds)
        let rebounds = count(.rebounds)
        line.offensiveRebounds = offensive ?? 0
        line.defensiveRebounds = defensive ?? 0
        // Only what the split does not cover. With both parts in the file, those are what counts.
        if offensive == nil || defensive == nil, let rebounds {
            let rest = rebounds - line.offensiveRebounds - line.defensiveRebounds
            if rest < 0 {
                problems.append("\(who): rebounds do not add up")
            } else if offensive != nil {
                line.defensiveRebounds = rest
            } else if defensive != nil {
                line.offensiveRebounds = rest
            } else {
                line.unsplitRebounds = rest
            }
        }

        line.assists = count(.assists) ?? 0
        line.steals = count(.steals) ?? 0
        line.blocks = count(.blocks) ?? 0
        line.turnovers = count(.turnovers) ?? 0
        line.fouls = count(.fouls) ?? 0
        return line
    }

    /// Nil when the file has no such column. An empty cell is `blank`.
    mutating func count(_ column: Column, blank: Int? = 0) -> Int? {
        guard let text = columns.text(column, record) else { return nil }
        if ["", "-", "–", "—"].contains(text) { return blank }
        if let value = Reader.whole(text) { return value }
        problems.append("\(who): \"\(text)\" is not a whole number")
        return 0
    }

    /// Nil when the file has no such column.
    private mutating func shots(
        _ title: String, _ made: Column, _ attempts: Column, _ missed: Column
    ) -> (made: Int, attempts: Int)? {
        guard let text = columns.text(made, record) else { return nil }
        let parts = text.split { "-–/".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }
        let result: (made: Int, attempts: Int)
        if parts.count == 2, let first = Reader.whole(parts[0]), let second = Reader.whole(parts[1]) {
            result = (first, second)
        } else {
            let makes = count(made) ?? 0
            if let all = count(attempts) {
                result = (makes, all)
            } else if let misses = count(missed) {
                result = (makes, makes + misses)
            } else {
                result = (makes, makes)
                if makes > 0 { withoutAttempts.insert(title) }
            }
        }
        if result.made > result.attempts {
            problems.append("\(who): \(result.made) \(title) made from \(result.attempts) attempts")
        }
        return result
    }

    /// Spreadsheets sometimes write 12 as 12.0.
    private static func whole(_ text: String) -> Int? {
        guard let value = Double(text), value >= 0, value < 100_000, value == value.rounded() else { return nil }
        return Int(value)
    }
}
