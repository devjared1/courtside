import XCTest
@testable import StatKit

final class GameTests: XCTestCase {
    func testUndoTakesBackOnlyThisPhonesStats() {
        var game = makeGame()
        game.play([.twoMade, .steal], by: ann, on: phoneA)
        game.play([.threeMade], by: opponentNine, side: .them, on: phoneB)

        game.undoLast(by: phoneA)
        game.undoLast(by: phoneA)
        XCTAssertNil(game.undoLast(by: phoneA))
        XCTAssertEqual(game.points(.us), 0)
        XCTAssertEqual(game.points(.them), 3)
    }

    func testEditingAnEvent() {
        var game = makeGame()
        game.play([.twoMade], by: ann)
        let event = game.events[0]
        XCTAssertNotNil(game.editEvent(event.id, playerID: bea.id, kind: .threeMade, period: 2))
        XCTAssertEqual(game.points(.us, in: .period(2)), 3)
        XCTAssertEqual(BoxScore(game: game, side: .us).rows.map(\.line.points), [0, 3])
        // Saving without changing anything is not a change.
        XCTAssertNil(game.editEvent(event.id, playerID: bea.id, kind: .threeMade, period: 2))
    }

    func testPhonesAgreeAfterWorkingApart() {
        let start = makeGame()
        var a = start
        var b = start
        a.play([.twoMade, .foul], by: ann, on: phoneA)
        b.play([.threeMade, .turnover], by: opponentNine, side: .them, on: phoneB)
        b.savePlayer(Player(number: "3", name: ""), side: .them)
        a.setPeriod(2)
        b.setPeriod(3)

        let aBefore = a
        XCTAssertTrue(a.merge(b))
        XCTAssertTrue(b.merge(aBefore))
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.points(.us), 2)
        XCTAssertEqual(a.points(.them), 3)
        XCTAssertEqual(a.them.players.map(\.number), ["3", "9"])
        // Equal revisions: the phone further into the game wins.
        XCTAssertEqual(a.info.currentPeriod, 3)
        XCTAssertFalse(a.merge(b), "merging again changes nothing")
    }

    func testDeletedStatDoesNotComeBack() {
        var a = makeGame()
        a.play([.twoMade], by: ann)
        let stale = a
        a.undoLast(by: phoneA)
        a.merge(stale)
        XCTAssertEqual(a.points(.us), 0)

        var b = stale
        b.merge(a)
        XCTAssertEqual(b, a)
    }

    func testConflictingEditsSettleTheSameWayOnBothPhones() {
        var a = makeGame()
        a.play([.twoMade], by: ann)
        var b = a
        let id = a.events[0].id
        a.editEvent(id, playerID: bea.id, kind: .twoMade, period: 1)
        b.editEvent(id, playerID: ann.id, kind: .threeMade, period: 1)
        let aBefore = a
        a.merge(b)
        b.merge(aBefore)
        XCTAssertEqual(a, b)
    }

    func testPatchesCarryEachChange() throws {
        var a = makeGame()
        var b = a
        b.merge(a.record(.twoMade, side: .us, playerID: ann.id, deviceID: phoneA))
        b.merge(try XCTUnwrap(a.setPeriod(2)))
        b.merge(a.savePlayer(Player(number: "8", name: "Cy"), side: .us))
        b.merge(try XCTUnwrap(a.renameTeam(.them, to: "Wolves")))
        b.merge(try XCTUnwrap(a.setFinal(true)))
        b.merge(try XCTUnwrap(a.undoLast(by: phoneA)))
        XCTAssertEqual(a, b)
        XCTAssertEqual(b.them.name, "Wolves")
        XCTAssertNil(a.setFinal(true), "no patch when nothing changes")
    }

    func testAnotherGamesPatchIsIgnored() {
        var game = makeGame()
        var other = makeGame()
        XCTAssertFalse(game.merge(other.record(.twoMade, side: .us, playerID: nil, deviceID: phoneB)))
        XCTAssertFalse(game.merge(other))
    }

    func testLateEventIsPlacedByTime() {
        var game = makeGame()
        game.play([.steal, .assist], by: ann)
        game.record(.foul, side: .us, playerID: ann.id, deviceID: phoneA, at: Date(timeIntervalSinceReferenceDate: 0.5))
        XCTAssertEqual(game.events.map(\.kind), [.steal, .foul, .assist])
    }
}
