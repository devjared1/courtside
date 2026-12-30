import XCTest

/// Walks through the app with made-up data, checking the main path and taking the screenshots that
/// the CI run publishes.
@MainActor
final class CourtsideUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-demo"]
        app.launch()
    }

    func testTrackAWholeGame() {
        shot("01-games")
        tap(app.buttons["newGame"])
        let opponent = app.textFields["opponentName"]
        tap(opponent)
        opponent.typeText("Tigers")
        shot("02-new-game")
        tap(app.buttons["startGame"])

        // Player then stat, and stat then player.
        tap(app.buttons["player-12"])
        tap(app.buttons["stat-three_made"])
        expectLastPlay("Emery Gray · 3PT made")
        tap(app.buttons["stat-fg_made"])
        tap(app.buttons["player-5"])
        expectLastPlay("Casey Ellis · 2PT made")

        // The shooter stays selected between free throws.
        tap(app.buttons["player-10"])
        tap(app.buttons["stat-block"])
        expectLastPlay("Devon Frost · Block")

        tap(app.buttons["player-23"])
        tap(app.buttons["stat-ft_made"])
        tap(app.buttons["stat-ft_miss"])
        expectLastPlay("Jamie Moss · Free throw missed")
        tap(app.buttons["undo"])
        expectLastPlay("Jamie Moss · Free throw made")

        tap(app.buttons["opponentPoints"])
        tap(app.buttons["2 points"])
        expectLastPlay("Tigers · 2PT made")

        endPeriod("Start Q2")
        endPeriod("Start Q3")
        XCTAssertTrue(app.navigationBars["Halftime"].waitForExistence(timeout: 5), "no halftime recap")
        shot("05-halftime")
        tap(app.navigationBars["Halftime"].buttons["Done"])
        endPeriod("Start Q4")
        endPeriod("Finish game")
        XCTAssertTrue(app.buttons["scopePicker"].waitForExistence(timeout: 5), "no game recap")
        // 3 + 2 + 1 for us, 2 for them.
        XCTAssertTrue(app.staticTexts["6"].exists)
    }

    func testLiveGameInProgress() {
        tap(row("Hawks vs Bears"))
        tap(app.buttons["player-12"])
        shot("03-live")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["stat-foul"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["stat-foul"].isHittable, "the stat pad does not fit in landscape")
        shot("04-live-landscape")
        XCUIDevice.shared.orientation = .portrait

        tap(app.buttons["More"])
        tap(app.buttons["Edit plays"])
        XCTAssertTrue(app.navigationBars["Plays"].waitForExistence(timeout: 5))
        shot("09-edit-plays")
    }

    func testRecapSeasonAndTeams() {
        tap(row("Hawks vs Wolves"))
        XCTAssertTrue(app.buttons["scopePicker"].waitForExistence(timeout: 5))
        shot("06-recap")
        app.swipeUp()
        shot("07-box-score")

        tap(app.buttons["Season"])
        XCTAssertTrue(app.staticTexts.matching(labelled("Record")).firstMatch.waitForExistence(timeout: 5))
        shot("08-season")

        tap(app.buttons["Teams"])
        tap(row("Hawks"))
        XCTAssertTrue(row("Emery Gray").waitForExistence(timeout: 5))
        shot("10-roster")
    }

    func testImportSeasonTotals() {
        tap(app.buttons["Season"])
        tap(app.buttons["seasonMenu"])
        tap(app.buttons["Import totals (CSV)"])
        XCTAssertTrue(app.buttons["confirmImport"].waitForExistence(timeout: 5), "the file was not read")
        shot("11-import")
        tap(app.buttons["confirmImport"])

        let imported = app.staticTexts["season so far.csv"]
        XCTAssertTrue(imported.waitForExistence(timeout: 5), "the totals are not on the season screen")
        app.swipeUp()
        shot("12-season-with-import")

        // Not on the roster before, so the import added them.
        tap(app.buttons["Teams"])
        tap(row("Hawks"))
        app.swipeUp()
        XCTAssertTrue(row("Riley Stone").waitForExistence(timeout: 5), "the new player is not on the roster")
        XCTAssertFalse(row("B. Dunn").exists, "B. Dunn was not matched to Blake Dunn")
    }

    // MARK: Helpers

    /// List rows and tiles are read out as one element, so match on part of the label.
    private func labelled(_ text: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", text) }

    private func row(_ text: String) -> XCUIElement { app.buttons.matching(labelled(text)).firstMatch }

    private func tap(_ element: XCUIElement, line: UInt = #line) {
        let first = element.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10), "\(element) is not on screen", line: line)
        first.tap()
    }

    private func endPeriod(_ choice: String, line: UInt = #line) {
        tap(app.buttons["endPeriod"], line: line)
        tap(app.buttons[choice], line: line)
    }

    private func expectLastPlay(_ text: String, line: UInt = #line) {
        let bar = app.staticTexts["lastPlay"]
        let result = XCTWaiter().wait(for: [expectation(for: labelled(text), evaluatedWith: bar)], timeout: 5)
        XCTAssertEqual(result, .completed, "last play is \"\(bar.label)\", not \"\(text)\"", line: line)
    }

    private func shot(_ name: String) {
        // Let animations finish.
        Thread.sleep(forTimeInterval: 0.8)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
