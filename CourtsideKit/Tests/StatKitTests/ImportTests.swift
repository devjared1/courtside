import XCTest
@testable import StatKit

final class ImportTests: XCTestCase {
    private func read(_ text: String, team: String = "Hawks") throws -> StatFile {
        try StatFile(data: Data(text.utf8), teamName: team)
    }

    private func assertProblem(_ text: String, _ check: (StatFile.Problem) -> Bool, line: UInt = #line) {
        XCTAssertThrowsError(try read(text), line: line) { error in
            XCTAssertTrue((error as? StatFile.Problem).map(check) ?? false, "\(error)", line: line)
        }
    }

    // MARK: Reading a file

    func testShortColumnNames() throws {
        let file = try read("""
            No,Player,GP,PTS,FGM,FGA,3PM,3PA,FTM,FTA,OREB,DREB,REB,AST,STL,BLK,TOV,PF,FG%
            4,Ann,6,31,12,30,3,11,4,6,5,9,14,8,7,2,10,12,40.0
            11,"Bea ""B"" Ray",5,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,
            ,Total,6,31,12,30,3,11,4,6,5,9,14,9,7,2,10,12,40.0
            """)
        XCTAssertEqual(file.rows.map(\.name), ["Ann", "Bea \"B\" Ray"])
        XCTAssertEqual(file.rows.map(\.gamesPlayed), [6, 5])
        XCTAssertEqual(file.games, 6)
        let line = file.rows[0].line
        // Field goals include the threes.
        XCTAssertEqual([line.twoMade, line.twoAttempts, line.threeMade, line.threeAttempts], [9, 19, 3, 11])
        XCTAssertEqual([line.freeThrowsMade, line.freeThrowAttempts, line.points], [4, 6, 31])
        XCTAssertEqual([line.offensiveRebounds, line.defensiveRebounds, line.rebounds], [5, 9, 14])
        XCTAssertEqual([line.assists, line.steals, line.blocks, line.turnovers, line.fouls], [8, 7, 2, 10, 12])
        XCTAssertEqual(file.notes, ["Rows left out: Total."])
    }

    func testDatabaseColumnNames() throws {
        let file = try read("""
            player_name,two_point_attempts,two_point_made,three_point_attempts,three_point_made,\
            free_throw_attempts,free_throws,offensive_rebounds,defensive_rebounds,assists,steals,blocks,turnovers,fouls
            Ann,10,5,4,1,3,2,1,2,3,4,5,6,7
            """)
        let line = file.rows[0].line
        XCTAssertEqual([line.twoMade, line.twoAttempts, line.threeMade, line.threeAttempts], [5, 10, 1, 4])
        XCTAssertEqual([line.freeThrowsMade, line.freeThrowAttempts], [2, 3])
        XCTAssertEqual([line.assists, line.steals, line.blocks, line.turnovers, line.fouls], [3, 4, 5, 6, 7])
        XCTAssertNil(file.games, "the file does not say")
        XCTAssertEqual(file.notes, [])
    }

    func testSpelledOutNamesTitleRowTabsAndPairs() throws {
        let file = try read(
            "Hawks season\r\n\r\n#\tAthlete Name\t2-Pointers\t3PT Made\t3PT Missed\tFree Throws Made\tFree Throws Attempted\tOff. Rebounds\tTotal Rebounds\r\n"
                + "#4\tAnn\t5-10\t2\t3\t1.0\t2\t3\t8\r\n"
        )
        XCTAssertEqual(file.rows[0].number, "4")
        let line = file.rows[0].line
        XCTAssertEqual([line.twoMade, line.twoAttempts, line.threeMade, line.threeAttempts], [5, 10, 2, 5])
        XCTAssertEqual([line.freeThrowsMade, line.freeThrowAttempts], [1, 2])
        XCTAssertEqual([line.offensiveRebounds, line.defensiveRebounds, line.unsplitRebounds], [3, 5, 0])
    }

    func testReboundsWithoutASplitStillCount() throws {
        let file = try read("Player,REB\n12 Jordan Lee,9")
        XCTAssertEqual(file.rows[0].line.rebounds, 9)
        XCTAssertEqual([file.rows[0].number, file.rows[0].name], ["12", "Jordan Lee"])
        XCTAssertTrue(file.notes.contains { $0.contains("not split") })
        XCTAssertTrue(file.notes.contains { $0.contains("blocks") }, "missing stats are named")
    }

    func testOneRowPerGameIsAddedUp() throws {
        let file = try read("""
            Game,Player,2PM,2PA
            Bears,Ann,2,4
            Bears,Bea,1,1
            Wolves,Ann,3,5
            Wolves,Bea,0,0
            Comets,Ann,1,1
            """)
        XCTAssertEqual(file.rows.map(\.line.twoMade), [6, 1])
        XCTAssertEqual(file.rows.map(\.gamesPlayed), [3, 1])
        XCTAssertEqual(file.games, 3)
    }

    func testThingsWorthANote() throws {
        let file = try read("Player,PTS,2PM,Mood\nAnn,9,4,Good")
        XCTAssertTrue(file.notes.contains { $0.contains("Ann (file 9, shots 8)") })
        XCTAssertTrue(file.notes.contains { $0.contains("No attempts in the file for 2-pointers") })
        XCTAssertTrue(file.notes.contains("Columns not used: Mood."))
    }

    func testFilesThatCannotBeRead() {
        assertProblem("hello") { $0 == .noHeader }
        assertProblem("Player,AST\n") { $0 == .noPlayers }
        assertProblem("Player,AST\nAnn,1.5") { $0 == .badValues(["Ann: \"1.5\" is not a whole number"]) }
        assertProblem("Player,AST\nAnn,-2") { $0 == .badValues(["Ann: \"-2\" is not a whole number"]) }
        assertProblem("Player,3PM,3PA\nAnn,4,2") { $0 == .badValues(["Ann: 4 3-pointers made from 2 attempts"]) }
        assertProblem("Player,FGM,FGA,3PM,3PA\nAnn,1,5,2,3") {
            $0 == .badValues(["Ann: field goals and 3-pointers do not add up"])
        }
        assertProblem("Team,Player,AST\nBears,Ann,1\nWolves,Bea,1") { $0 == .otherTeams(["Bears", "Wolves"]) }
        XCTAssertThrowsError(try StatFile(data: Data([0x50, 0x4B, 0x03, 0x04, 0x00]), teamName: "Hawks"))
    }

    func testReadsItsOwnExports() throws {
        var game = makeGame()
        game.play([.twoMade, .threeMissed, .block], by: ann)
        game.setPeriod(2)
        game.play([.threeMade, .defensiveRebound], by: ann)
        game.play([.foul], by: bea)
        game.play([.twoMade], by: opponentNine, side: .them)
        game.setFinal(true)
        let expected = BoxScore(game: game, side: .us).rows.map(\.line)

        // Has every quarter and both teams in it.
        XCTAssertEqual(try read(CSV.boxScore(game)).rows.map(\.line), expected)
        let stats = SeasonStats(teamID: game.us.teamID, games: [game], season: nil)
        let season = try read(CSV.season(stats))
        XCTAssertEqual(season.rows.map(\.line), expected)
        XCTAssertEqual(season.games, 1)
    }

    // MARK: Who is who

    func testMatchingPlayers() throws {
        let roster = [
            Player(number: "4", name: "Ann Lee"), Player(number: "11", name: "Bea Ray"),
            Player(number: "12", name: "Cy Moss"), Player(number: "20", name: "Dee Hart"),
            Player(number: "21", name: "Dee Lane"), Player(number: "30", name: "José Cruz"),
        ]
        let file = try read("""
            No,Player,AST
            4,"Lee, Ann",1
            11,B. Ray,1
            ,Cy,1
            ,Dee,1
            4,Zoe Park,1
            ,jose cruz,1
            """)
        let matches = ImportDraft.match(file.rows, to: roster)
        let names = file.rows.map { row in roster.first { $0.id == matches[row.id] }?.name }
        // Two players are called Dee, and Zoe only shares a number with Ann.
        XCTAssertEqual(names, ["Ann Lee", "Bea Ray", "Cy Moss", nil, nil, "José Cruz"])
    }

    // MARK: Adding it to the season

    func testDraftToSeason() throws {
        let team = Team(name: "Hawks", players: [ann, bea])
        let file = try read("Player,2PM,2PA,BLK\nAnn,10,20,4\nBea,3,9,0\nNew Kid,1,2,0\nCoach,0,0,0")
        var draft = ImportDraft(file: file, team: team)
        XCTAssertFalse(draft.isReady, "nobody has said how many games")
        draft.games = 5
        draft.wins = 4
        draft.losses = 2
        XCTAssertFalse(draft.isReady, "more results than games")
        draft.losses = 1
        XCTAssertTrue(draft.isReady)
        draft.entries[1].games = 3
        draft.entries[3].target = .skip

        let (totals, newPlayers) = draft.result(season: "2026-27", fileName: "stats.csv")
        XCTAssertEqual(newPlayers.map(\.name), ["New Kid"])
        XCTAssertEqual(totals.players.map(\.games), [5, 3, 5])
        XCTAssertEqual(totals.players.map(\.player.id), [ann.id, bea.id, newPlayers[0].id])

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = ISO8601DateFormatter().date(from: "2026-12-30T18:00:00Z")!
        var game = Game(info: GameInfo(date: day), us: GameTeam(team), them: GameTeam(name: "Bears"))
        game.play([.twoMade, .block], by: ann)
        game.play([.freeThrowMade], by: nil, side: .them)
        game.setFinal(true)

        func stats(_ season: String?, games: [Game]) -> SeasonStats {
            SeasonStats(teamID: team.id, games: games, imports: [totals], season: season, calendar: calendar)
        }
        let season = stats("2026-27", games: [game])
        XCTAssertEqual([season.gamesPlayed, season.wins, season.losses], [6, 5, 1])
        XCTAssertEqual(season.rows.map(\.player.name), ["Ann", "Bea", "New Kid"])
        XCTAssertEqual(season.rows.map(\.gamesPlayed), [6, 3, 5])
        XCTAssertEqual([season.rows[0].line.points, season.rows[0].line.blocks], [22, 5])
        XCTAssertEqual(season.total.points, 30)
        XCTAssertTrue(stats("2025-26", games: [game]).isEmpty)
        // Before the first game in the app.
        XCTAssertEqual(stats(nil, games: []).teamName, "Hawks")
        XCTAssertEqual(SeasonStats.seasons(for: team.id, in: [], imports: [totals]), ["2026-27"])
    }

    func testImportsAreSaved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(folder: folder)
        var line = StatLine()
        for kind in StatKind.allCases { line.add(kind) }
        line.unsplitRebounds = 3
        let totals = SeasonImport(
            teamID: UUID(), teamName: "Hawks", season: "2026-27", fileName: "stats.csv",
            importedAt: Date(timeIntervalSinceReferenceDate: 0), games: 5,
            players: [.init(player: ann, games: 5, line: line)]
        )
        try store.save([totals])
        XCTAssertEqual(try store.load().imports, [totals])
    }

    func testASavedLineWithoutANewerStatStillOpens() throws {
        let line = try JSONDecoder().decode(StatLine.self, from: Data(#"{"twoMade":2,"twoAttempts":3}"#.utf8))
        XCTAssertEqual([line.points, line.blocks], [4, 0])
    }
}
