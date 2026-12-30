import Foundation

/// The part of a game being looked at.
public enum StatScope: Hashable, Sendable {
    case game
    case firstHalf
    case secondHalf
    case period(Int)

    public func contains(period: Int, format: GameFormat) -> Bool {
        switch self {
        case .game: return true
        case .firstHalf: return period <= format.halftimePeriod
        case .secondHalf: return period > format.halftimePeriod && period <= format.regulationPeriods
        case .period(let wanted): return period == wanted
        }
    }

    public func label(format: GameFormat) -> String {
        switch self {
        case .game: return "Game"
        case .firstHalf: return "1st half"
        case .secondHalf: return "2nd half"
        case .period(let period): return format.label(for: period)
        }
    }

    /// Everything a game can be split into. A game played in halves has no separate half scopes.
    public static func all(for game: Game) -> [StatScope] {
        let halves: [StatScope] = game.info.format == .quarters ? [.firstHalf, .secondHalf] : []
        return [.game] + halves + game.periods.map { .period($0) }
    }

    /// The first half, however this game divides it.
    public static func halftime(_ format: GameFormat) -> StatScope {
        format == .quarters ? .firstHalf : .period(1)
    }
}

public struct StatLine: Hashable, Sendable {
    public var twoMade = 0
    public var twoAttempts = 0
    public var threeMade = 0
    public var threeAttempts = 0
    public var freeThrowsMade = 0
    public var freeThrowAttempts = 0
    public var offensiveRebounds = 0
    public var defensiveRebounds = 0
    /// Imported rebounds that were not split into offensive and defensive.
    public var unsplitRebounds = 0
    public var assists = 0
    public var steals = 0
    public var blocks = 0
    public var turnovers = 0
    public var fouls = 0

    public init() {}

    public var points: Int { twoMade * 2 + threeMade * 3 + freeThrowsMade }
    /// Field goals are twos and threes together, as in any box score.
    public var fieldGoalsMade: Int { twoMade + threeMade }
    public var fieldGoalAttempts: Int { twoAttempts + threeAttempts }
    public var rebounds: Int { offensiveRebounds + defensiveRebounds + unsplitRebounds }

    public var twoPercent: Double? { StatLine.percent(twoMade, twoAttempts) }
    public var threePercent: Double? { StatLine.percent(threeMade, threeAttempts) }
    public var fieldGoalPercent: Double? { StatLine.percent(fieldGoalsMade, fieldGoalAttempts) }
    public var freeThrowPercent: Double? { StatLine.percent(freeThrowsMade, freeThrowAttempts) }

    /// Nil with no attempts, which is not the same as 0%.
    static func percent(_ made: Int, _ attempts: Int) -> Double? {
        attempts == 0 ? nil : Double(made) / Double(attempts) * 100
    }

    public mutating func add(_ kind: StatKind) {
        switch kind {
        case .twoMade: twoMade += 1; twoAttempts += 1
        case .twoMissed: twoAttempts += 1
        case .threeMade: threeMade += 1; threeAttempts += 1
        case .threeMissed: threeAttempts += 1
        case .freeThrowMade: freeThrowsMade += 1; freeThrowAttempts += 1
        case .freeThrowMissed: freeThrowAttempts += 1
        case .offensiveRebound: offensiveRebounds += 1
        case .defensiveRebound: defensiveRebounds += 1
        case .assist: assists += 1
        case .steal: steals += 1
        case .block: blocks += 1
        case .turnover: turnovers += 1
        case .foul: fouls += 1
        }
    }

    /// Every stored count and the name it is saved under.
    private static var counts: [(name: String, value: WritableKeyPath<StatLine, Int>)] {
        [
            ("twoMade", \.twoMade), ("twoAttempts", \.twoAttempts),
            ("threeMade", \.threeMade), ("threeAttempts", \.threeAttempts),
            ("freeThrowsMade", \.freeThrowsMade), ("freeThrowAttempts", \.freeThrowAttempts),
            ("offensiveRebounds", \.offensiveRebounds), ("defensiveRebounds", \.defensiveRebounds),
            ("unsplitRebounds", \.unsplitRebounds),
            ("assists", \.assists), ("steals", \.steals), ("blocks", \.blocks),
            ("turnovers", \.turnovers), ("fouls", \.fouls),
        ]
    }

    public static func + (a: StatLine, b: StatLine) -> StatLine {
        var sum = a
        for (_, value) in counts { sum[keyPath: value] += b[keyPath: value] }
        return sum
    }
}

/// Saved by name with anything missing read as 0, so a stat added later does not make older files
/// unreadable.
extension StatLine: Codable {
    public init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.singleValueContainer().decode([String: Int].self)
        for (name, value) in StatLine.counts { self[keyPath: value] = saved[name] ?? 0 }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: StatLine.counts.map { ($0.name, self[keyPath: $0.value]) }))
    }
}

/// One team's box score for one part of a game.
public struct BoxScore: Sendable {
    public struct Row: Identifiable, Hashable, Sendable {
        public let player: Player
        public let line: StatLine
        public var id: UUID { player.id }
    }

    public let teamName: String
    public let rows: [Row]
    /// Stats credited to the team instead of a player. Nil when there are none.
    public let teamLine: StatLine?
    public let total: StatLine

    public init(game: Game, side: Side, scope: StatScope = .game) {
        let team = game.team(side)
        var lines: [UUID: StatLine] = [:]
        var unassigned = StatLine()
        var total = StatLine()

        for event in game.events where !event.isDeleted && event.side == side
            && scope.contains(period: event.period, format: game.info.format) {
            total.add(event.kind)
            if let player = team.player(event.playerID) {
                lines[player.id, default: StatLine()].add(event.kind)
            } else {
                unassigned.add(event.kind)
            }
        }

        teamName = team.name
        rows = team.players
            .filter { $0.isActive || lines[$0.id] != nil }
            .sorted(by: Player.jerseyOrder)
            .map { Row(player: $0, line: lines[$0.id] ?? StatLine()) }
        teamLine = unassigned == StatLine() ? nil : unassigned
        self.total = total
    }

    public struct Leader: Hashable, Sendable {
        public let category: String
        public let player: Player
        public let value: Int
    }

    /// The top player in each main category. Categories nobody has registered in are left out.
    public var leaders: [Leader] {
        let categories: [(String, KeyPath<StatLine, Int>)] = [
            ("Points", \.points), ("Rebounds", \.rebounds), ("Assists", \.assists), ("Steals", \.steals),
            ("Blocks", \.blocks),
        ]
        return categories.compactMap { name, value in
            // The first of equals, which is the lowest jersey number.
            guard let best = rows.map({ $0.line[keyPath: value] }).max(), best > 0,
                  let row = rows.first(where: { $0.line[keyPath: value] == best })
            else { return nil }
            return Leader(category: name, player: row.player, value: best)
        }
    }
}
