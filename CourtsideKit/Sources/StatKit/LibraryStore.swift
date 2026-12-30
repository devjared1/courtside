import Foundation

/// Saves teams and games as JSON files: one for the teams and one per game. Every tap rewrites only
/// the current game, and each write replaces the file in one step, so a crash cannot leave half a file.
public struct LibraryStore: Sendable {
    public struct Contents: Sendable {
        public var teams: [Team] = []
        public var games: [Game] = []
        /// Files that could not be read. They are left on disk.
        public var unreadable: [String] = []
    }

    private let teamsFile: URL
    private let gamesFolder: URL

    public init(folder: URL) throws {
        teamsFile = folder.appendingPathComponent("teams.json")
        gamesFolder = folder.appendingPathComponent("games", isDirectory: true)
        try FileManager.default.createDirectory(at: gamesFolder, withIntermediateDirectories: true)
    }

    public func load() throws -> Contents {
        let files = FileManager.default
        var contents = Contents()

        if files.fileExists(atPath: teamsFile.path) {
            let data = try Data(contentsOf: teamsFile)
            if let teams = try? JSONDecoder().decode([Team].self, from: data) {
                contents.teams = teams
            } else {
                // Move it out of the way, or the next save would overwrite it.
                let aside = teamsFile.deletingLastPathComponent()
                    .appendingPathComponent("teams-unreadable-\(UUID().uuidString).json")
                try files.moveItem(at: teamsFile, to: aside)
                contents.unreadable.append(aside.lastPathComponent)
            }
        }

        for file in try files.contentsOfDirectory(at: gamesFolder, includingPropertiesForKeys: nil)
        where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let game = try? JSONDecoder().decode(Game.self, from: data) {
                contents.games.append(game)
            } else {
                contents.unreadable.append(file.lastPathComponent)
            }
        }
        return contents
    }

    public func save(_ teams: [Team]) throws {
        try JSONEncoder().encode(teams).write(to: teamsFile, options: .atomic)
    }

    public func save(_ game: Game) throws {
        try JSONEncoder().encode(game).write(to: file(for: game.id), options: .atomic)
    }

    public func deleteGame(_ id: UUID) throws {
        try FileManager.default.removeItem(at: file(for: id))
    }

    private func file(for id: UUID) -> URL {
        gamesFolder.appendingPathComponent("\(id.uuidString).json")
    }
}
