import Foundation

/// Saves everything as JSON files: one for the teams, one for the imported totals and one per game. Every tap rewrites only
/// the current game, and each write replaces the file in one step, so a crash cannot leave half a file.
public struct LibraryStore: Sendable {
    public struct Contents: Sendable {
        public var teams: [Team] = []
        public var games: [Game] = []
        public var imports: [SeasonImport] = []
        /// Files that could not be read. They are left on disk.
        public var unreadable: [String] = []
    }

    private let teamsFile: URL
    private let importsFile: URL
    private let gamesFolder: URL

    public init(folder: URL) throws {
        teamsFile = folder.appendingPathComponent("teams.json")
        importsFile = folder.appendingPathComponent("imports.json")
        gamesFolder = folder.appendingPathComponent("games", isDirectory: true)
        try FileManager.default.createDirectory(at: gamesFolder, withIntermediateDirectories: true)
    }

    public func load() throws -> Contents {
        let files = FileManager.default
        var contents = Contents()

        contents.teams = try list(teamsFile, &contents.unreadable)
        contents.imports = try list(importsFile, &contents.unreadable)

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

    /// Empty when the file does not exist yet.
    private func list<Item: Decodable>(_ file: URL, _ unreadable: inout [String]) throws -> [Item] {
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        if let items = try? JSONDecoder().decode([Item].self, from: data) { return items }
        // Move it out of the way, or the next save would overwrite it.
        let name = file.deletingPathExtension().lastPathComponent
        let aside = file.deletingLastPathComponent()
            .appendingPathComponent("\(name)-unreadable-\(UUID().uuidString).json")
        try files.moveItem(at: file, to: aside)
        unreadable.append(aside.lastPathComponent)
        return []
    }

    public func save(_ teams: [Team]) throws {
        try JSONEncoder().encode(teams).write(to: teamsFile, options: .atomic)
    }

    public func save(_ imports: [SeasonImport]) throws {
        try JSONEncoder().encode(imports).write(to: importsFile, options: .atomic)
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
