import XCTest
@testable import StatKit

final class SeasonAndExportTests: XCTestCase {
    private var utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + "T18:00:00Z")! }

    func testSeasonLabel() {
        XCTAssertEqual(Season.label(for: date("2026-11-20"), calendar: utc), "2026-27")
        XCTAssertEqual(Season.label(for: date("2027-02-01"), calendar: utc), "2026-27")
        XCTAssertEqual(Season.label(for: date("2027-07-01"), calendar: utc), "2027-28")
        XCTAssertEqual(Season.label(for: date("1999-12-01"), calendar: utc), "1999-00")
    }

    /// Three finished games this season, one last season and one still being played.
    private func library() -> (team: UUID, games: [Game]) {
        let team = UUID()
        func game(_ day: String, ours: [StatKind], theirs: [StatKind], final: Bool = true) -> Game {
            var game = Game(
                info: GameInfo(date: date(day)),
                us: GameTeam(teamID: team, name: "Hawks", players: [ann, bea]), them: GameTeam(name: "Bears")
            )
            game.play(ours, by: ann)
            game.play(theirs, by: nil, side: .them)
            if final { game.setFinal(true) }
            return game
        }
        return (team, [
            game("2026-11-20", ours: [.threeMade, .twoMissed], theirs: [.twoMade]),
            game("2026-12-05", ours: [.twoMade], theirs: [.threeMade]),
            // Opponent not tracked, so there is no result.
            game("2026-12-09", ours: [.twoMade, .assist], theirs: []),
            game("2026-02-01", ours: [.freeThrowMade], theirs: [.twoMade]),
            game("2026-12-20", ours: [.threeMade], theirs: [], final: false),
        ])
    }

    func testSeasonTotals() {
        let (team, games) = library()
        let stats = SeasonStats(teamID: team, games: games, season: "2026-27", calendar: utc)
        XCTAssertEqual(stats.games.count, 3)
        XCTAssertEqual([stats.wins, stats.losses, stats.ties], [1, 1, 0])
        XCTAssertEqual(stats.total.points, 7)
        XCTAssertEqual(stats.rows.map(\.player.name), ["Ann", "Bea"])
        XCTAssertEqual(stats.rows.map(\.gamesPlayed), [3, 0])
        XCTAssertEqual(stats.rows[0].line.fieldGoalAttempts, 4)

        XCTAssertEqual(SeasonStats(teamID: team, games: games, season: nil, calendar: utc).games.count, 4)
        XCTAssertEqual(SeasonStats.seasons(for: team, in: games, calendar: utc), ["2026-27", "2025-26"])
    }

    func testSeasonFromTheOpponentsSide() {
        let (_, games) = library()
        let stats = SeasonStats(teamID: games[1].them.teamID, games: games, season: nil, calendar: utc)
        XCTAssertEqual([stats.wins, stats.total.points], [1, 3])
        XCTAssertEqual(stats.teamName, "Bears")
    }

    func testCSVEscaping() {
        XCTAssertEqual(CSV.escape("Lee, Jo"), "\"Lee, Jo\"")
        XCTAssertEqual(CSV.escape("6'2\" Al"), "\"6'2\"\" Al\"")
        XCTAssertEqual(CSV.escape("plain"), "plain")
    }

    func testExportsHaveOneFieldPerColumn() {
        let (team, games) = library()
        let files = [
            CSV.boxScore(games[0]), CSV.playByPlay(games[0]),
            CSV.season(SeasonStats(teamID: team, games: games, season: nil, calendar: utc)),
        ]
        for file in files {
            let lines = file.components(separatedBy: "\r\n").filter { !$0.isEmpty }
            let widths = Set(lines.map { $0.components(separatedBy: ",").count })
            XCTAssertGreaterThan(lines.count, 1)
            XCTAssertEqual(widths.count, 1, "uneven rows in:\n\(file)")
        }
        XCTAssertTrue(files[0].contains("Hawks,Q1,4,Ann,3,0,1,1,1,1,2"))
    }

    func testRosterParser() {
        let text = "12 Jordan Lee\n#3 Sam\n 00, Al Ray \n\nNo Number\n45\n3rd String\n7\tTabbed Name"
        let players = RosterParser.players(from: text)
        XCTAssertEqual(players.map(\.number), ["12", "3", "00", "", "45", "", "7"])
        XCTAssertEqual(
            players.map(\.name), ["Jordan Lee", "Sam", "Al Ray", "No Number", "", "3rd String", "Tabbed Name"]
        )
    }

    func testStoreRoundTripKeepsUnreadableFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(folder: folder)
        XCTAssertTrue(try store.load().games.isEmpty)

        var game = makeGame(date: Date())
        game.record(.steal, side: .us, playerID: ann.id, deviceID: phoneA)
        let team = Team(name: "Hawks", players: [ann])
        try store.save(game)
        try store.save([team])
        var loaded = try store.load()
        XCTAssertEqual(loaded.games, [game])
        XCTAssertEqual(loaded.teams, [team])

        try Data("nope".utf8).write(to: folder.appendingPathComponent("teams.json"))
        try Data("nope".utf8).write(to: folder.appendingPathComponent("games/broken.json"))
        loaded = try store.load()
        XCTAssertEqual(loaded.unreadable.count, 2)
        XCTAssertEqual(loaded.games, [game])
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(left.contains { $0.hasPrefix("teams-unreadable") })

        try store.deleteGame(game.id)
        XCTAssertTrue(try store.load().games.isEmpty)
    }
}
