import Foundation

/// The two teams in a game. `us` is the team of whoever created the game.
public enum Side: String, Codable, CaseIterable, Sendable {
    case us
    case them

    public var other: Side { self == .us ? .them : .us }
}

/// Something two phones can both change. When copies differ, the higher revision wins; on a tie the
/// `tieBreaker` decides, so both phones pick the same copy whichever order they merge in.
/// `tieBreaker` has to cover every field that can change.
public protocol Revised {
    var revision: Int { get }
    var tieBreaker: String { get }
}

extension Revised {
    func beats(_ other: Self) -> Bool {
        revision != other.revision ? revision > other.revision : tieBreaker > other.tieBreaker
    }
}

public struct Player: Codable, Identifiable, Hashable, Sendable, Revised {
    public let id: UUID
    /// Text, because 0 and 00 are different players.
    public var number: String
    public var name: String
    /// False once removed. The record stays so that stats already recorded keep their name.
    public var isActive: Bool
    public var revision: Int

    public init(id: UUID = UUID(), number: String, name: String, isActive: Bool = true, revision: Int = 0) {
        self.id = id
        self.number = number
        self.name = name
        self.isActive = isActive
        self.revision = revision
    }

    /// The name, or the number for an opponent known only by jersey.
    public var displayName: String {
        if !name.isEmpty { return name }
        return number.isEmpty ? "Unnamed" : "#\(number)"
    }

    public var tieBreaker: String { "\(isActive ? 0 : 1)|\(number)|\(name)" }

    /// Jersey order: 0, 00, 1, 2, 10, then players without a number by name.
    public static func jerseyOrder(_ a: Player, _ b: Player) -> Bool {
        func key(_ p: Player) -> (Int, Int, String, String) {
            (Int(p.number) ?? Int.max, p.number.count, p.name.lowercased(), p.id.uuidString)
        }
        return key(a) < key(b)
    }
}

/// A team in the library, with its current roster.
public struct Team: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var players: [Player]
    /// True for teams the user coaches or follows; false for opponents.
    public var isMine: Bool

    public init(id: UUID = UUID(), name: String, players: [Player] = [], isMine: Bool = true) {
        self.id = id
        self.name = name
        self.players = players
        self.isMine = isMine
    }

    public var activePlayers: [Player] {
        players.filter(\.isActive).sorted(by: Player.jerseyOrder)
    }
}

/// A team as it was for one game. A copy, so later roster changes do not rewrite old games.
public struct GameTeam: Codable, Hashable, Sendable, Revised {
    public var teamID: UUID
    public var name: String
    public var players: [Player]
    public var revision: Int

    public init(teamID: UUID = UUID(), name: String, players: [Player] = [], revision: Int = 0) {
        self.teamID = teamID
        self.name = name
        self.players = players
        self.revision = revision
    }

    public init(_ team: Team) {
        self.init(teamID: team.id, name: team.name, players: team.activePlayers)
    }

    /// Players merge one by one, so only the name and team are compared here.
    public var tieBreaker: String { "\(name)|\(teamID.uuidString)" }

    public var activePlayers: [Player] {
        players.filter(\.isActive).sorted(by: Player.jerseyOrder)
    }

    public func player(_ id: UUID?) -> Player? {
        guard let id else { return nil }
        return players.first { $0.id == id }
    }
}

public enum GameFormat: String, Codable, CaseIterable, Sendable {
    case quarters
    case halves

    public var regulationPeriods: Int { self == .quarters ? 4 : 2 }
    /// Halftime comes at the end of this period.
    public var halftimePeriod: Int { regulationPeriods / 2 }

    /// Q1 to Q4 or H1 and H2, then OT, 2OT and so on.
    public func label(for period: Int) -> String {
        if period <= regulationPeriods {
            return (self == .quarters ? "Q" : "H") + String(period)
        }
        let overtime = period - regulationPeriods
        return overtime == 1 ? "OT" : "\(overtime)OT"
    }
}

public struct GameInfo: Codable, Hashable, Sendable, Revised {
    public var date: Date
    public var location: String
    public var format: GameFormat
    public var currentPeriod: Int
    public var isFinal: Bool
    public var revision: Int

    public init(
        date: Date = Date(), location: String = "", format: GameFormat = .quarters,
        currentPeriod: Int = 1, isFinal: Bool = false, revision: Int = 0
    ) {
        self.date = date
        self.location = location
        self.format = format
        self.currentPeriod = currentPeriod
        self.isFinal = isFinal
        self.revision = revision
    }

    /// Starts with progress through the game, so a tie goes to the phone that is further along.
    public var tieBreaker: String {
        let period = String(format: "%03d", currentPeriod)
        return "\(isFinal ? 1 : 0)|\(period)|\(date.timeIntervalSinceReferenceDate)|\(location)|\(format.rawValue)"
    }
}

/// One recorded stat. Everything the app shows is counted from these; no totals are stored.
public struct StatEvent: Codable, Identifiable, Hashable, Sendable, Revised {
    public let id: UUID
    public let side: Side
    /// Nil for a stat credited to the team rather than a player.
    public var playerID: UUID?
    public var kind: StatKind
    public var period: Int
    public let recordedAt: Date
    /// The phone that recorded it, so Undo only takes back your own taps.
    public let deviceID: UUID
    public var revision: Int
    /// Deleted events are kept and marked, or the other phone would send them straight back.
    public var isDeleted: Bool

    public init(
        id: UUID = UUID(), side: Side, playerID: UUID?, kind: StatKind, period: Int,
        recordedAt: Date = Date(), deviceID: UUID, revision: Int = 0, isDeleted: Bool = false
    ) {
        self.id = id
        self.side = side
        self.playerID = playerID
        self.kind = kind
        self.period = period
        self.recordedAt = recordedAt
        self.deviceID = deviceID
        self.revision = revision
        self.isDeleted = isDeleted
    }

    public var tieBreaker: String {
        "\(isDeleted ? 1 : 0)|\(playerID?.uuidString ?? "")|\(kind.rawValue)|\(period)"
    }

    static func timeOrder(_ a: StatEvent, _ b: StatEvent) -> Bool {
        a.recordedAt != b.recordedAt ? a.recordedAt < b.recordedAt : a.id.uuidString < b.id.uuidString
    }
}
