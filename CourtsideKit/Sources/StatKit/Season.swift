import Foundation

public enum Season {
    /// "2026-27" for anything from July 2026 to June 2027.
    public static func label(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 0
        let start = (parts.month ?? 1) >= 7 ? year : year - 1
        return "\(start)-" + String(format: "%02d", (start + 1) % 100)
    }
}

public enum GameResult: String, Sendable {
    case win = "W"
    case loss = "L"
    case tie = "T"
}

/// One team's finished games and imported totals added together. A game still being played is not
/// included.
public struct SeasonStats: Sendable {
    public struct PlayerGame: Identifiable, Sendable {
        public let game: Game
        public let line: StatLine
        public var id: UUID { game.id }
    }

    public struct Row: Identifiable, Sendable {
        public let player: Player
        /// Newest first. Only games in which the player has at least one stat.
        public let games: [PlayerGame]
        /// Totals from before the app was used, not split into games.
        public let importedGames: Int
        public let importedLine: StatLine
        /// Games and imported totals together.
        public let line: StatLine
        public var id: UUID { player.id }
        public var gamesPlayed: Int { games.count + importedGames }
    }

    public let teamID: UUID
    public let teamName: String
    /// Newest first.
    public let games: [Game]
    public let imports: [SeasonImport]
    public let rows: [Row]
    public let total: StatLine
    public let wins: Int
    public let losses: Int
    public let ties: Int

    public var gamesPlayed: Int { games.count + imports.reduce(0) { $0 + $1.games } }
    public var isEmpty: Bool { games.isEmpty && imports.isEmpty }

    /// - Parameter season: a `Season.label`, or nil for every season.
    public init(
        teamID: UUID, games allGames: [Game], imports allImports: [SeasonImport] = [], season: String?,
        calendar: Calendar = .current
    ) {
        let imports = allImports.filter { $0.teamID == teamID && (season == nil || $0.season == season) }
        let games = allGames
            .filter { $0.info.isFinal && $0.side(ofTeam: teamID) != nil }
            .filter { season == nil || Season.label(for: $0.info.date, calendar: calendar) == season }
            .sorted { $0.info.date > $1.info.date }

        var players: [UUID: Player] = [:]
        var playerGames: [UUID: [PlayerGame]] = [:]
        var total = StatLine()
        var results: [GameResult: Int] = [:]

        for game in games {
            guard let side = game.side(ofTeam: teamID) else { continue }
            let box = BoxScore(game: game, side: side)
            total = total + box.total
            if let result = SeasonStats.result(of: game, for: teamID) { results[result, default: 0] += 1 }
            for row in box.rows {
                // Newest game first, so this keeps the latest name and number.
                if players[row.id] == nil { players[row.id] = row.player }
                if row.line != StatLine() {
                    playerGames[row.id, default: []].append(PlayerGame(game: game, line: row.line))
                }
            }
        }

        var importedGames: [UUID: Int] = [:]
        var importedLines: [UUID: StatLine] = [:]
        for totals in imports.flatMap(\.players) {
            total = total + totals.line
            if players[totals.player.id] == nil { players[totals.player.id] = totals.player }
            importedGames[totals.player.id, default: 0] += totals.games
            importedLines[totals.player.id] = (importedLines[totals.player.id] ?? StatLine()) + totals.line
        }

        self.teamID = teamID
        self.games = games
        self.imports = imports
        self.teamName = games.first.flatMap { game in game.side(ofTeam: teamID).map { game.team($0).name } } ?? imports.first?.teamName ?? ""
        self.total = total
        wins = imports.reduce(results[.win] ?? 0) { $0 + $1.wins }
        losses = imports.reduce(results[.loss] ?? 0) { $0 + $1.losses }
        ties = results[.tie] ?? 0
        rows = players.values.sorted(by: Player.jerseyOrder).map { player in
            let own = playerGames[player.id] ?? []
            let imported = importedLines[player.id] ?? StatLine()
            return Row(
                player: player, games: own, importedGames: importedGames[player.id] ?? 0, importedLine: imported,
                line: own.reduce(imported) { $0 + $1.line }
            )
        }
    }

    /// Nil when one side has no stats at all: the opponent was not tracked, so nobody knows who won.
    public static func result(of game: Game, for teamID: UUID) -> GameResult? {
        guard let side = game.side(ofTeam: teamID), game.hasStats(for: .us), game.hasStats(for: .them)
        else { return nil }
        let own = game.points(side)
        let other = game.points(side.other)
        return own == other ? .tie : (own > other ? .win : .loss)
    }

    /// Seasons a team has finished games or imported totals in, newest first.
    public static func seasons(
        for teamID: UUID, in games: [Game], imports: [SeasonImport] = [], calendar: Calendar = .current
    ) -> [String] {
        let labels = games
            .filter { $0.info.isFinal && $0.side(ofTeam: teamID) != nil }
            .map { Season.label(for: $0.info.date, calendar: calendar) }
            + imports.filter { $0.teamID == teamID }.map(\.season)
        return Set(labels).sorted(by: >)
    }
}
