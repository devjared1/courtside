import XCTest
@testable import StatKit

final class BoxScoreTests: XCTestCase {
    func testEveryStatLandsInItsColumn() {
        var game = makeGame()
        game.play(StatKind.allCases, by: ann)
        let line = BoxScore(game: game, side: .us).rows[0].line

        XCTAssertEqual(line.points, 6)
        XCTAssertEqual([line.twoMade, line.twoAttempts], [1, 2])
        XCTAssertEqual([line.threeMade, line.threeAttempts], [1, 2])
        XCTAssertEqual([line.fieldGoalsMade, line.fieldGoalAttempts], [2, 4])
        XCTAssertEqual([line.freeThrowsMade, line.freeThrowAttempts], [1, 2])
        XCTAssertEqual([line.offensiveRebounds, line.defensiveRebounds, line.rebounds], [1, 1, 2])
        XCTAssertEqual([line.assists, line.steals, line.blocks, line.turnovers, line.fouls], [1, 1, 1, 1, 1])
        XCTAssertEqual(line.fieldGoalPercent, 50)
    }

    func testNoAttemptsIsNotZeroPercent() {
        XCTAssertNil(StatLine().threePercent)
    }

    func testPeriodsAndHalvesSplitTheGame() {
        var game = makeGame()
        for period in 1...5 {
            game.setPeriod(period)
            game.play([.twoMade], by: ann)
        }
        XCTAssertEqual(game.points(.us), 10)
        XCTAssertEqual(game.points(.us, in: .firstHalf), 4)
        // Overtime belongs to the game but to neither half.
        XCTAssertEqual(game.points(.us, in: .secondHalf), 4)
        XCTAssertEqual(game.points(.us, in: .period(5)), 2)
        XCTAssertEqual(game.periods, [1, 2, 3, 4, 5])
        XCTAssertEqual(StatScope.period(5).label(format: .quarters), "OT")
        XCTAssertEqual(StatScope.period(6).label(format: .quarters), "2OT")
    }

    func testPeriodsNotPlayedYet() {
        var game = makeGame()
        XCTAssertFalse(game.hasPlayed(1))
        game.play([.foul], by: ann)
        XCTAssertTrue(game.hasPlayed(1))
        game.setPeriod(3)
        // Nobody did anything in the second quarter, but it was played.
        XCTAssertEqual((1...4).map(game.hasPlayed), [true, true, false, false])
        game.setFinal(true)
        XCTAssertEqual((1...4).map(game.hasPlayed), [true, true, true, false])
    }

    func testHalvesFormat() {
        var game = makeGame(format: .halves)
        game.play([.threeMade], by: ann)
        game.setPeriod(2)
        game.play([.twoMade], by: ann)
        XCTAssertEqual(game.points(.us, in: .halftime(.halves)), 3)
        XCTAssertEqual(StatScope.all(for: game).map { $0.label(format: .halves) }, ["Game", "H1", "H2"])
    }

    func testTeamStatsCountInTheTotalOnly() {
        var game = makeGame()
        game.play([.twoMade], by: ann)
        game.play([.turnover, .threeMade], by: nil)
        let box = BoxScore(game: game, side: .us)
        XCTAssertEqual(box.total.points, 5)
        XCTAssertEqual(box.teamLine?.points, 3)
        XCTAssertEqual(box.rows.map(\.line.points), [2, 0])
        XCTAssertNil(BoxScore(game: game, side: .them).teamLine)
    }

    func testRemovedPlayerShowsOnlyWithStats() {
        var game = makeGame()
        game.play([.foul], by: ann)
        for player in [ann, bea] {
            var removed = player
            removed.isActive = false
            game.savePlayer(removed, side: .us)
        }
        XCTAssertEqual(BoxScore(game: game, side: .us).rows.map(\.player.name), ["Ann"])
        XCTAssertTrue(game.us.activePlayers.isEmpty)
    }

    func testLeaders() {
        var game = makeGame()
        game.play([.twoMade, .assist], by: ann)
        game.play([.threeMade, .assist], by: bea)
        let leaders = BoxScore(game: game, side: .us).leaders
        XCTAssertEqual(leaders.map(\.category), ["Points", "Assists"])
        // Ann wins the tie on assists by jersey number.
        XCTAssertEqual(leaders.map(\.player.name), ["Bea", "Ann"])
    }

    func testJerseyOrder() {
        let players = ["10", "", "2", "00", "0"].map { Player(number: $0, name: "") }
        XCTAssertEqual(players.sorted(by: Player.jerseyOrder).map(\.number), ["0", "00", "2", "10", ""])
    }
}
