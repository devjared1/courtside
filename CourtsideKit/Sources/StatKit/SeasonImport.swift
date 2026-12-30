import Foundation

/// Season totals from before the app was used. Kept apart from the games, because nobody knows which
/// game each stat came from, and so an import can be removed again.
public struct SeasonImport: Codable, Identifiable, Hashable, Sendable {
    public struct PlayerTotals: Codable, Hashable, Sendable {
        /// A copy, so the name survives the player leaving the roster.
        public var player: Player
        public var games: Int
        public var line: StatLine

        public init(player: Player, games: Int, line: StatLine) {
            self.player = player
            self.games = games
            self.line = line
        }
    }

    public let id: UUID
    public var teamID: UUID
    public var teamName: String
    /// A `Season.label`.
    public var season: String
    public var fileName: String
    public var importedAt: Date
    public var games: Int
    public var wins: Int
    public var losses: Int
    public var players: [PlayerTotals]

    public init(
        id: UUID = UUID(), teamID: UUID, teamName: String, season: String, fileName: String,
        importedAt: Date = Date(), games: Int, wins: Int = 0, losses: Int = 0, players: [PlayerTotals]
    ) {
        self.id = id
        self.teamID = teamID
        self.teamName = teamName
        self.season = season
        self.fileName = fileName
        self.importedAt = importedAt
        self.games = games
        self.wins = wins
        self.losses = losses
        self.players = players
    }
}

/// A file that has been read, while the user checks who is who and how many games it covers.
public struct ImportDraft: Sendable {
    public enum Target: Hashable, Sendable {
        case newPlayer
        case player(UUID)
        case skip
    }

    public struct Entry: Identifiable, Sendable {
        public let row: StatFile.Row
        public var target: Target
        /// Set by the user when the file does not say. Nil means every game.
        public var games: Int?
        public var id: Int { row.id }
    }

    public let team: Team
    public var entries: [Entry]
    /// 0 until the user fills it in, when the file does not say.
    public var games: Int
    public var wins = 0
    public var losses = 0

    public init(file: StatFile, team: Team) {
        self.team = team
        games = file.games ?? 0
        let matches = ImportDraft.match(file.rows, to: team.activePlayers)
        entries = file.rows.map { row in
            Entry(row: row, target: matches[row.id].map { .player($0) } ?? .newPlayer)
        }
    }

    public func gamesPlayed(_ entry: Entry) -> Int {
        // Somebody without a single stat has not played as far as the app can tell.
        entry.row.gamesPlayed ?? (entry.row.line == StatLine() ? 0 : min(entry.games ?? games, games))
    }

    /// The team cannot have played fewer games than one of its players.
    public var fewestGames: Int { entries.filter { $0.target != .skip }.compactMap(\.row.gamesPlayed).max() ?? 0 }

    public var isReady: Bool {
        games > 0 && games >= fewestGames && wins + losses <= games && entries.contains { $0.target != .skip }
    }

    /// What to save, and the players to add to the roster.
    public func result(season: String, fileName: String) -> (totals: SeasonImport, newPlayers: [Player]) {
        var newPlayers: [Player] = []
        var totals: [SeasonImport.PlayerTotals] = []
        for entry in entries {
            let player: Player
            switch entry.target {
            case .skip:
                continue
            case .newPlayer:
                player = Player(number: entry.row.number, name: entry.row.name)
                newPlayers.append(player)
            case .player(let id):
                guard let known = team.players.first(where: { $0.id == id }) else { continue }
                player = known
            }
            totals.append(.init(player: player, games: gamesPlayed(entry), line: entry.row.line))
        }
        let result = SeasonImport(
            teamID: team.id, teamName: team.name, season: season, fileName: fileName,
            games: games, wins: wins, losses: losses, players: totals
        )
        return (result, newPlayers)
    }

    // MARK: Who is who

    /// Players by row id. Surest matches first: the full name, then the number with a name that does
    /// not contradict it, then part of a name that only one player has.
    static func match(_ rows: [StatFile.Row], to players: [Player]) -> [Int: UUID] {
        let tests: [(StatFile.Row, Player) -> Bool] = [
            { row, player in !row.name.isEmpty && words(row.name) == words(player.name) },
            { row, player in
                let names = (words(row.name), words(player.name))
                return !row.number.isEmpty && row.number == player.number
                    && (names.0.isEmpty || names.1.isEmpty || !names.0.isDisjoint(with: names.1))
            },
            { row, player in
                let names = (words(row.name), words(player.name))
                return !names.0.isEmpty && !names.1.isEmpty
                    && (isShort(names.0, for: names.1) || isShort(names.1, for: names.0))
            },
        ]
        var matches: [Int: UUID] = [:]
        for test in tests {
            let openRows = rows.filter { matches[$0.id] == nil }
            let openPlayers = players.filter { player in !matches.values.contains(player.id) }
            for row in openRows {
                let found = openPlayers.filter { test(row, $0) }
                // Two candidates on either side means it is a guess, so leave it to the user.
                if found.count == 1, openRows.filter({ test($0, found[0]) }).count == 1 {
                    matches[row.id] = found[0].id
                }
            }
        }
        return matches
    }

    /// "Jordan", "J Lee" and "Lee" are all short for "Jordan Lee".
    private static func isShort(_ short: Set<String>, for full: Set<String>) -> Bool {
        short.allSatisfy { word in full.contains { $0.hasPrefix(word) } }
    }

    /// "Lee, Jordan" and "jordan lee" are the same person.
    private static func words(_ name: String) -> Set<String> {
        let plain = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return Set(plain.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}
