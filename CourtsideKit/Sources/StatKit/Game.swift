import Foundation

public struct Game: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public private(set) var info: GameInfo
    public private(set) var us: GameTeam
    public private(set) var them: GameTeam
    /// Every event including deleted ones, in the order they happened.
    public private(set) var events: [StatEvent]

    public init(id: UUID = UUID(), info: GameInfo = GameInfo(), us: GameTeam, them: GameTeam, events: [StatEvent] = []) {
        self.id = id
        self.info = info
        self.us = us
        self.them = them
        self.events = events.sorted(by: StatEvent.timeOrder)
    }

    // MARK: Reading

    public var liveEvents: [StatEvent] { events.filter { !$0.isDeleted } }

    public func team(_ side: Side) -> GameTeam { side == .us ? us : them }

    public func side(ofTeam teamID: UUID) -> Side? {
        if us.teamID == teamID { return .us }
        if them.teamID == teamID { return .them }
        return nil
    }

    public func hasStats(for side: Side) -> Bool {
        events.contains { !$0.isDeleted && $0.side == side }
    }

    public func points(_ side: Side, in scope: StatScope = .game) -> Int {
        events.reduce(0) { total, event in
            guard !event.isDeleted, event.side == side, scope.contains(period: event.period, format: info.format)
            else { return total }
            return total + event.kind.points
        }
    }

    public var periodLabel: String { info.format.label(for: info.currentPeriod) }

    public var title: String { "\(us.name) vs \(them.name)" }

    /// Regulation periods, plus any overtime that was played or has stats in it.
    public var periods: [Int] {
        let lastWithStats = liveEvents.map(\.period).max() ?? 1
        return Array(1...max(info.format.regulationPeriods, info.currentPeriod, lastWithStats))
    }

    /// False for a period that has not been played yet, which is not the same as nobody scoring in it.
    public func hasPlayed(_ period: Int) -> Bool {
        period < info.currentPeriod || (info.isFinal && period == info.currentPeriod)
            || events.contains { !$0.isDeleted && $0.period == period }
    }

    // MARK: Changing
    //
    // Each change returns the patch to send to the other phone.

    @discardableResult
    public mutating func record(
        _ kind: StatKind, side: Side, playerID: UUID?, deviceID: UUID, at date: Date = Date()
    ) -> GamePatch {
        let event = StatEvent(
            side: side, playerID: playerID, kind: kind, period: info.currentPeriod,
            recordedAt: date, deviceID: deviceID
        )
        insert(event)
        return GamePatch(gameID: id, events: [event])
    }

    /// The newest stat this phone recorded that still counts.
    public func lastEvent(by deviceID: UUID) -> StatEvent? {
        events.last { $0.deviceID == deviceID && !$0.isDeleted }
    }

    @discardableResult
    public mutating func undoLast(by deviceID: UUID) -> GamePatch? {
        guard let last = lastEvent(by: deviceID) else { return nil }
        return deleteEvent(last.id)
    }

    @discardableResult
    public mutating func deleteEvent(_ eventID: UUID) -> GamePatch? {
        changeEvent(eventID) { $0.isDeleted = true }
    }

    @discardableResult
    public mutating func editEvent(_ eventID: UUID, playerID: UUID?, kind: StatKind, period: Int) -> GamePatch? {
        changeEvent(eventID) {
            $0.playerID = playerID
            $0.kind = kind
            $0.period = period
        }
    }

    private mutating func changeEvent(_ eventID: UUID, _ change: (inout StatEvent) -> Void) -> GamePatch? {
        guard let index = events.firstIndex(where: { $0.id == eventID }) else { return nil }
        let before = events[index]
        change(&events[index])
        guard events[index] != before else { return nil }
        events[index].revision += 1
        return GamePatch(gameID: id, events: [events[index]])
    }

    @discardableResult
    public mutating func setPeriod(_ period: Int) -> GamePatch? {
        changeInfo { $0.currentPeriod = max(1, period) }
    }

    @discardableResult
    public mutating func setFinal(_ isFinal: Bool) -> GamePatch? {
        changeInfo { $0.isFinal = isFinal }
    }

    @discardableResult
    public mutating func setDetails(date: Date, location: String) -> GamePatch? {
        changeInfo {
            $0.date = date
            $0.location = location
        }
    }

    private mutating func changeInfo(_ change: (inout GameInfo) -> Void) -> GamePatch? {
        let before = info
        change(&info)
        guard info != before else { return nil }
        info.revision += 1
        return GamePatch(gameID: id, info: info)
    }

    /// Adds a player, or replaces the one with the same id.
    @discardableResult
    public mutating func savePlayer(_ player: Player, side: Side) -> GamePatch {
        var team = self.team(side)
        var saved = player
        if let index = team.players.firstIndex(where: { $0.id == player.id }) {
            saved.revision = team.players[index].revision + 1
            team.players[index] = saved
        } else {
            team.players.append(saved)
        }
        team.players.sort(by: Player.jerseyOrder)
        setTeam(team, side)
        return GamePatch(gameID: id, side: side, team: team)
    }

    @discardableResult
    public mutating func renameTeam(_ side: Side, to name: String) -> GamePatch? {
        var team = self.team(side)
        guard !name.isEmpty, team.name != name else { return nil }
        team.name = name
        team.revision += 1
        setTeam(team, side)
        return GamePatch(gameID: id, side: side, team: team)
    }

    private mutating func setTeam(_ team: GameTeam, _ side: Side) {
        if side == .us { us = team } else { them = team }
    }

    private mutating func insert(_ event: StatEvent) {
        // Nearly always the newest, so look for its place from the end.
        let index = events.lastIndex { StatEvent.timeOrder($0, event) }.map { $0 + 1 } ?? 0
        events.insert(event, at: index)
    }

    // MARK: Merging

    /// Folds in changes from the other phone. Safe to repeat and to apply in any order: both phones
    /// end up with the same game. Returns whether anything changed.
    @discardableResult
    public mutating func merge(_ patch: GamePatch) -> Bool {
        guard patch.gameID == id else { return false }
        let before = self
        if let info = patch.info, info.beats(self.info) { self.info = info }
        if let us = patch.us { self.us = Game.merged(self.us, us) }
        if let them = patch.them { self.them = Game.merged(self.them, them) }

        if !patch.events.isEmpty {
            var byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for event in patch.events {
                if let mine = byID[event.id], !event.beats(mine) { continue }
                byID[event.id] = event
            }
            events = byID.values.sorted(by: StatEvent.timeOrder)
        }
        return self != before
    }

    @discardableResult
    public mutating func merge(_ other: Game) -> Bool {
        guard other.id == id else { return false }
        return merge(GamePatch(gameID: id, info: other.info, us: other.us, them: other.them, events: other.events))
    }

    private static func merged(_ mine: GameTeam, _ theirs: GameTeam) -> GameTeam {
        var result = theirs.beats(mine) ? theirs : mine
        var players = mine.players
        for player in theirs.players {
            if let index = players.firstIndex(where: { $0.id == player.id }) {
                if player.beats(players[index]) { players[index] = player }
            } else {
                players.append(player)
            }
        }
        result.players = players.sorted(by: Player.jerseyOrder)
        return result
    }
}

/// A change to a game, small enough to send on every tap.
public struct GamePatch: Codable, Hashable, Sendable {
    public let gameID: UUID
    public var info: GameInfo?
    public var us: GameTeam?
    public var them: GameTeam?
    public var events: [StatEvent]

    public init(gameID: UUID, info: GameInfo? = nil, us: GameTeam? = nil, them: GameTeam? = nil, events: [StatEvent] = []) {
        self.gameID = gameID
        self.info = info
        self.us = us
        self.them = them
        self.events = events
    }

    init(gameID: UUID, side: Side, team: GameTeam) {
        self.init(gameID: gameID, us: side == .us ? team : nil, them: side == .them ? team : nil)
    }
}
