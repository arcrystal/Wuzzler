import XCTest

final class DailyGameUITests: XCTestCase {
    private func launch(day: String = "2027-01-01", extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "-WuzzlerUITestGuest", "-WuzzlerUITestResetState", "-WuzzlerUITestDay", day,
            "-tutorial_seen_rhymeagrams", "YES", "-tutorial_seen_diagone", "YES", "-tutorial_seen_tumblepuns", "YES"
        ] + extra
        app.launch()
        XCTAssertTrue(item("main-tab-play", in: app).waitForExistence(timeout: 12))
        return app
    }

    private func item(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 6))
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    private func play(_ game: String, in app: XCUIApplication) {
        let card = item("play-game-card-" + game, in: app)
        reveal(card, in: app)
        XCTAssertTrue(card.isEnabled)
        card.tap()
        let start = app.buttons[game.lowercased() + "-start-button"]
        reveal(start, in: app)
        start.tap()
        XCTAssertTrue(app.buttons["Pause Game"].waitForExistence(timeout: 9))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // Keep iPhone play in portrait. On iPad, exercise actual window-size
    // changes during the same solve and check that the controls stay usable.
    private func rotateTablet(_ app: XCUIApplication, to orientation: UIDeviceOrientation, capture name: String) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = orientation
        let resized = NSPredicate { _, _ in
            let size = app.windows.firstMatch.frame.size
            return size.width > 0 && size.height > 0 && (size.width > size.height) == orientation.isLandscape
        }
        let ready = XCTNSPredicateExpectation(predicate: resized, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["Pause Game"].isHittable)
        capture(name)
    }

    override func tearDown() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .portrait
        }
        super.tearDown()
    }

    private func enter(_ letters: String, in app: XCUIApplication) {
        for letter in letters {
            let key = app.buttons[String(letter)].firstMatch
            XCTAssertTrue(key.isHittable, "Inaccessible keyboard key \(letter)")
            key.tap()
        }
    }

    private func assertComplete(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Share Results"].waitForExistence(timeout: 12))
        let back = app.buttons["Back to Home"]
        reveal(back, in: app)
        back.tap()
        XCTAssertTrue(item("main-tab-play", in: app).waitForExistence(timeout: 6))
    }

    private func checkFirstSharePreview(in app: XCUIApplication) {
        let share = app.buttons["Share Results"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 12))
        reveal(share, in: app)
        share.tap()

        // The sheet used to present empty text on the first tap after a solve.
        let preview = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Wuzzler — RhymeAGram")
        ).firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 12))
        let close = app.buttons["Close"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: close)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        capture("First share preview")
        close.tap()
        // The system sheet can still be animating when its preview first appears.
        if !preview.waitForNonExistence(timeout: 3), close.isHittable {
            close.tap()
        }
        XCTAssertTrue(preview.waitForNonExistence(timeout: 8))
    }

    func testPrelaunchAndExpiredDatesStayLocked() {
        for day in ["2026-12-31", "2029-01-01"] {
            let app = launch(day: day)
            for game in ["diagone", "rhymeAGrams", "tumblePuns"] {
                let card = item("play-game-card-\(game)", in: app)
                XCTAssertTrue(card.exists)
                XCTAssertFalse(card.isEnabled)
            }
            if day == "2026-12-31" {
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "January 1, 2027")).firstMatch.exists)
            }
            app.terminate()
        }
    }

    func testRhymeControlsAndCompleteSolve() {
        let app = launch()
        capture("Launch day")
        play("rhymeAGrams", in: app)
        capture("RhymeAGram")
        for name in ["Back", "Pause Game", "Delete", "Z", "M"] {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.isHittable, name)
            XCTAssertTrue(app.frame.contains(button.frame), "\(name) at \(button.frame) outside \(app.frame)")
        }
        enter("DX", in: app)
        app.buttons["Delete"].tap()
        let first = item("rhyme-answer-1", in: app)
        XCTAssertEqual(first.value as? String, "D")
        rotateTablet(app, to: .landscapeLeft, capture: "RhymeAGram landscape")
        XCTAssertEqual(first.value as? String, "D")
        rotateTablet(app, to: .portrait, capture: "RhymeAGram after rotating back")
        app.buttons["Pause Game"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        app.buttons["Resume"].tap()
        XCTAssertEqual(first.value as? String, "D")
        app.buttons["Back"].tap()
        app.buttons["Resume"].tap()
        enter("IMELIMEMIMETIME", in: app)
        checkFirstSharePreview(in: app)
        assertComplete(app)
    }

    func testDiagoneCompleteSolveWithoutDragging() {
        let app = launch()
        play("diagone", in: app)
        rotateTablet(app, to: .landscapeRight, capture: "Diagone landscape")
        let positions = app.buttons["Chip positions"]
        XCTAssertTrue(positions.waitForExistence(timeout: 6))
        XCTAssertTrue(positions.isHittable)
        positions.tap()
        let first = app.buttons["position-p1-Lower"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        capture("Chip positions")
        first.tap()
        XCTAssertTrue(first.isSelected)
        app.buttons["position-p1-Tray"].tap()
        XCTAssertFalse(first.isSelected)
        for index in 1...10 {
            let target = index.isMultiple(of: 2) ? "Lower" : "Upper"
            let button = app.buttons["position-p\(index)-\(target)"]
            XCTAssertTrue(button.exists)
            button.tap()
            XCTAssertTrue(button.isSelected)
        }
        let row = item("diagone-row-1", in: app)
        XCTAssertTrue(row.label.contains("diagonal blank, P, O, R, T, S"))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        capture("Diagone ready for diagonal")
        enter("STRIKE", in: app)
        assertComplete(app)
    }

    func testTumblePunClueAndCompleteSolve() {
        let app = launch()
        play("tumblePuns", in: app)
        capture("TumblePun")
        rotateTablet(app, to: .landscapeLeft, capture: "TumblePun landscape")
        enter("THUMPLAPDOGPROFILEDRIVEWAY", in: app)
        XCTAssertTrue(item("tumble-clue", in: app).waitForExistence(timeout: 5))
        capture("TumblePun clue")
        enter("DREADFUL", in: app)
        assertComplete(app)
    }

    func testInterruptionAndNextDayArchivePreserveLetters() {
        let app = launch(extra: ["-appearance_mode", "dark"])
        play("rhymeAGrams", in: app)
        enter("DI", in: app)
        XCUIDevice.shared.press(.home)
        app.activate()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 9))
        resume.tap()
        let first = item("rhyme-answer-1", in: app)
        XCTAssertEqual(first.value as? String, "D, I")
        enter("M", in: app)
        app.buttons["Pause Game"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 6))
        app.terminate()

        // Leave the original save on disk, as on an actual upgrade or relaunch.
        app.launchArguments.removeAll { $0 == "-WuzzlerUITestResetState" }
        app.launchArguments = app.launchArguments.map { $0 == "2027-01-01" ? "2027-01-02" : $0 }
        app.launch()
        let archive = item("play-archive-button", in: app)
        XCTAssertTrue(archive.waitForExistence(timeout: 12))
        reveal(archive, in: app)
        archive.tap()
        item("archive-game-rhymeAGrams", in: app).tap()
        let previous = item("archive-date-2027-01-01", in: app)
        reveal(previous, in: app)
        previous.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 9))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Practice for")).firstMatch.exists)
        resume.tap()
        XCTAssertEqual(first.value as? String, "D, I, M")
        capture("Practice after relaunch")
    }

    func testAccessibilityTextKeepsGameControlsReachable() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let archive = item("play-archive-button", in: app)
        XCTAssertTrue(archive.waitForExistence(timeout: 8))
        XCTAssertTrue(archive.isHittable)
        play("rhymeAGrams", in: app)
        capture("Large type")
        enter("D", in: app)
        app.buttons["Delete"].tap()
        app.buttons["Pause Game"].tap()
        let back = app.buttons["Back to Home"]
        reveal(back, in: app)
        back.tap()
        XCTAssertTrue(item("main-tab-play", in: app).waitForExistence(timeout: 6))
    }
}
