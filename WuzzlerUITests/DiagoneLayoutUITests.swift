import XCTest

final class DiagoneLayoutUITests: XCTestCase {
    func testDiagoneChipsVisible() {
        let app = XCUIApplication()
        openDiagone(in: app)

        let tray = app.otherElements["diagone-chip-tray"].frame.insetBy(dx: -1, dy: -1)
        for index in 1...10 {
            let chip = app.descendants(matching: .any)["diagone-chip-p\(index)"]
            XCTAssertTrue(chip.isHittable)
            XCTAssertTrue(tray.contains(chip.frame), "Chip \(index) at \(chip.frame) outside \(tray)")
        }

        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "diagone-chip-layout-\(UIDevice.current.name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDraggingChipToBoardAndBack() {
        let app = XCUIApplication()
        openDiagone(in: app)
        let board = app.otherElements["diagone-board"]
        let chip = app.buttons.matching(identifier: "diagone-chip-p1")
        let target = board.coordinate(withNormalizedOffset: CGVector(dx: 5.5 / 6, dy: 0.5 / 6))
        let origin = chip.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        origin.press(forDuration: 0.25, thenDragTo: target)
        XCTAssertTrue(chip.waitForValue("placed"), "Dragging to the board should place chip p1")
        target.press(forDuration: 0.25, thenDragTo: origin)
        XCTAssertTrue(chip.waitForValue("available"), "Dragging back should return chip p1 to the tray")
    }

    func testTappingPlacedDiagoneChipReturnsItToTray() {
        let app = XCUIApplication()
        openDiagone(in: app, launchArguments: ["-WuzzlerUITestPlaceDiagoneP1"])

        let board = app.otherElements["diagone-board"]
        let chip = app.buttons.matching(identifier: "diagone-chip-p1")
        XCTAssertTrue(board.waitForExistence(timeout: 4))
        XCTAssertTrue(chip.waitForValue("placed"), "The seeded chip should be on the board")

        let topRightTarget = board.coordinate(withNormalizedOffset: CGVector(dx: 5.5 / 6.0, dy: 0.5 / 6.0))
        topRightTarget.tap()

        XCTAssertTrue(chip.waitForValue("available"), "Tapping should return chip p1 to the tray")
        XCTAssertTrue(chip.firstMatch.isHittable)
    }

    private func openDiagone(in app: XCUIApplication, launchArguments: [String] = []) {
        app.launchArguments += [
            "-WuzzlerUITestResetState", "-WuzzlerUITestDay", "2027-01-01",
            "-WuzzlerUITestAuthenticated",
            "-tutorial_seen_diagone", "YES",
        ]
        app.launchArguments += launchArguments
        app.launch()

        let playTab = app.descendants(matching: .any)["main-tab-play"]
        _ = playTab.waitForExistence(timeout: 4)
        let diagoneCard = app.descendants(matching: .any)["play-game-card-diagone"]
        XCTAssertTrue(diagoneCard.waitForExistence(timeout: 8))
        diagoneCard.tap()

        let playButton = app.buttons["diagone-start-button"]
        let resumeButton = app.buttons["Resume"]
        if playButton.waitForExistence(timeout: 3) {
            playButton.tap()
            // Loading can finish before XCTest returns from tap(). The dedicated
            // PuzzleLoadingUITests cover that transient state; wait for the board here.
        } else if resumeButton.waitForExistence(timeout: 3) {
            resumeButton.tap()
        } else {
            XCTAssertTrue(app.otherElements["diagone-chip-tray"].waitForExistence(timeout: 3))
        }

        XCTAssertTrue(app.otherElements["diagone-chip-tray"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.otherElements["diagone-board"].waitForExistence(timeout: 6))
    }
}

private extension XCUIElementQuery {
    func waitForValue(_ expectedValue: String) -> Bool {
        // Resolve the chip identifier and state in one accessibility snapshot.
        // Reading exists and value separately stalled on loaded CI simulators.
        matching(NSPredicate(format: "value == %@", expectedValue))
            .firstMatch.waitForExistence(timeout: 20)
    }
}
