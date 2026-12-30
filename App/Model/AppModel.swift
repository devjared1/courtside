import Foundation
import Observation
import PeerSync
import StatKit

/// The library of teams and games, and the only place that changes them. Every change is saved at
/// once and, when a second phone is connected, sent to it.
@MainActor
@Observable
final class AppModel {
    private(set) var teams: [Team] = []
    /// Newest first.
    private(set) var games: [Game] = []
    /// Season totals from before the app was used. Not shared with a second phone.
    private(set) var imports: [SeasonImport] = []
    /// Shown in an alert.
    private(set) var problem: String?
    var hasProblem: Bool {
        get { problem != nil }
        set { if !newValue { problem = nil } }
    }

    let sync: GameSync
    let deviceID: UUID

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let settings: LocalSettings
    /// Which team this phone is tracking, by game. Never sent as part of the game.
    private var trackedSides: [UUID: Side]

    init(folder: URL, defaults: UserDefaults) throws {
        store = try LibraryStore(folder: folder)
        settings = LocalSettings(defaults)
        deviceID = settings.deviceID
        trackedSides = settings.trackedSides
        sync = GameSync(deviceID: settings.deviceID, settings: settings)

        let contents = try store.load()
        teams = contents.teams
        games = contents.games
        imports = contents.imports
        sortGames()
        if !contents.unreadable.isEmpty {
            problem = "Some saved data could not be read and was left out: "
                + contents.unreadable.joined(separator: ", ")
        }

        sync.localGame = { [weak self] id in self?.game(id) }
        sync.trackedSide = { [weak self] id in self?.trackedSide(id) ?? .us }
        sync.onGame = { [weak self] game in self?.receive(game) }
        sync.onPatch = { [weak self] patch in self?.receive(patch) }
    }

    static func launch() -> AppModel {
        do {
            #if DEBUG
            if CommandLine.arguments.contains("-demo") { return try Demo.model() }
            #endif
            let folder = try FileManager.default
                .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Courtside", isDirectory: true)
            return try AppModel(folder: folder, defaults: .standard)
        } catch {
            // Without storage a whole game could be lost without anyone noticing.
            fatalError("The app's storage could not be opened: \(error)")
        }
    }

    // MARK: Games

    func game(_ id: UUID) -> Game? { games.first { $0.id == id } }

    func addGame(_ game: Game) {
        games.append(game)
        sortGames()
        save(game)
    }

    func deleteGame(_ id: UUID) {
        if sync.pairing?.gameID == id { sync.stop() }
        settings.setPairing(nil, for: id)
        attempt { try store.deleteGame(id) }
        games.removeAll { $0.id == id }
    }

    /// Runs one change, saves it and passes the patch on. Does nothing when the change returns nil.
    func change(_ id: UUID, _ edit: (inout Game) -> GamePatch?) {
        guard let index = games.firstIndex(where: { $0.id == id }), let patch = edit(&games[index]) else { return }
        save(games[index])
        sync.send(patch)
        if patch.info != nil { sortGames() }
    }

    func record(_ kind: StatKind, side: Side, playerID: UUID?, in id: UUID) {
        change(id) { $0.record(kind, side: side, playerID: playerID, deviceID: deviceID) }
    }

    /// Adds a player to a game and, if the team is in the library, to its roster.
    func addPlayer(_ player: Player, side: Side, in id: UUID) {
        change(id) { $0.savePlayer(player, side: side) }
        guard let teamID = game(id)?.team(side).teamID, var team = teams.first(where: { $0.id == teamID })
        else { return }
        team.players.append(player)
        saveTeam(team)
    }

    func trackedSide(_ id: UUID) -> Side { trackedSides[id] ?? .us }

    func setTrackedSide(_ side: Side, for id: UUID) {
        trackedSides[id] = side
        settings.trackedSides = trackedSides
        sync.trackedSideChanged()
    }

    private func receive(_ incoming: Game) {
        guard let index = games.firstIndex(where: { $0.id == incoming.id }) else { return addGame(incoming) }
        if games[index].merge(incoming) {
            save(games[index])
            sortGames()
        }
    }

    private func receive(_ patch: GamePatch) {
        guard let index = games.firstIndex(where: { $0.id == patch.gameID }), games[index].merge(patch) else { return }
        save(games[index])
        if patch.info != nil { sortGames() }
    }

    private func sortGames() { games.sort { $0.info.date > $1.info.date } }

    // MARK: Teams

    var myTeams: [Team] { teams.filter(\.isMine) }
    var opponents: [Team] { teams.filter { !$0.isMine } }

    /// Adds a team, or replaces the one with the same id.
    func saveTeam(_ team: Team) {
        if let index = teams.firstIndex(where: { $0.id == team.id }) {
            teams[index] = team
        } else {
            teams.append(team)
        }
        teams.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        attempt { try store.save(teams) }
    }

    func deleteTeam(_ id: UUID) {
        teams.removeAll { $0.id == id }
        attempt { try store.save(teams) }
    }

    // MARK: Imported totals

    /// Saves the totals, and adds players the team does not have yet to its roster.
    func addImport(_ totals: SeasonImport, newPlayers: [Player]) {
        if !newPlayers.isEmpty, var team = teams.first(where: { $0.id == totals.teamID }) {
            team.players += newPlayers
            saveTeam(team)
        }
        imports.append(totals)
        attempt { try store.save(imports) }
    }

    func deleteImport(_ id: UUID) {
        imports.removeAll { $0.id == id }
        attempt { try store.save(imports) }
    }

    // MARK: Saving

    private func save(_ game: Game) { attempt { try store.save(game) } }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { problem = "Your last change was not saved. \(error.localizedDescription)" }
    }
}

/// Small facts about this phone, kept out of the shared game files.
@MainActor
final class LocalSettings {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    lazy var deviceID: UUID = {
        if let saved = defaults.string(forKey: "deviceID").flatMap(UUID.init(uuidString:)) { return saved }
        let new = UUID()
        defaults.set(new.uuidString, forKey: "deviceID")
        return new
    }()

    var trackedSides: [UUID: Side] {
        get { read("trackedSides") ?? [:] }
        set { write(newValue, "trackedSides") }
    }

    func pairing(for id: UUID) -> GameSync.Pairing? { pairings[id] }

    func setPairing(_ pairing: GameSync.Pairing?, for id: UUID) { pairings[id] = pairing }

    private var pairings: [UUID: GameSync.Pairing] {
        get { read("pairings") ?? [:] }
        set { write(newValue, "pairings") }
    }

    private func read<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write<Value: Encodable>(_ value: Value, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
