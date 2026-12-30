import XCTest
@testable import Wuzzler

@MainActor
final class GameLifecycleTests: XCTestCase {
    private let day = PuzzleDay.firstDay

    override func setUp() {
        super.setUp()
        resetSaves()
    }

    override func tearDown() {
        resetSaves()
        super.tearDown()
    }

    nonisolated private func resetSaves() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasSuffix("_2027-01-01") {
            if ["diagone_", "tumblepuns_", "rhymeagrams_"].contains(where: key.hasPrefix) {
                defaults.removeObject(forKey: key)
            }
        }
    }

    func testSubsecondPausesClearAndRelaunchPreserveRankedClock() {
        var now = ContinuousClock.now
        let today = day
        let game = RhymeAGramsViewModel(puzzleDate: today, currentDay: { today })
        game.clockNow = { now }
        game.startGame()
        for _ in 0..<3 {
            game.resume()
            now += .milliseconds(400)
            game.pause()
            now += .seconds(50)
        }
        XCTAssertEqual(game.elapsedTime, 1.2, accuracy: 0.00001)
        game.resume()
        game.typeKey("D")
        now += .milliseconds(80)
        game.clearGame()
        XCTAssertTrue(game.started)
        XCTAssertEqual(game.elapsedTime, 1.28, accuracy: 0.00001)
        let restored = RhymeAGramsViewModel(puzzleDate: today, currentDay: { today })
        XCTAssertEqual(restored.answers, ["", "", "", ""])
        XCTAssertEqual(restored.elapsedTime, 1.28, accuracy: 0.00001)
        restored.clockNow = { now }
        restored.resume()
        now += .milliseconds(375)
        solve(restored)
        XCTAssertTrue(restored.finished)
        XCTAssertEqual(restored.finishTime, 1.655, accuracy: 0.00001)
        restored.clearGame()
        XCTAssertTrue(restored.finished)
        XCTAssertEqual(StreakManager.finishTime(game: .rhymeAGrams, on: today) ?? 0, 1.655, accuracy: 0.00001)
        let replay = RhymeAGramsViewModel(puzzleDate: today, countsTowardStats: false, currentDay: { PuzzleDay.addDays(1, to: today) })
        XCTAssertFalse(replay.started)
        replay.startGame()
        solve(replay)
        XCTAssertTrue(replay.finished)
        XCTAssertEqual(StreakManager.finishTime(game: .rhymeAGrams, on: today) ?? 0, 1.655, accuracy: 0.00001)
    }

    func testStalePuzzleCannotRestoreBoardOrShowCompletionInArchiveOrStats() throws {
        let today = day
        let defaults = UserDefaults.standard
        let game = RhymeAGramsViewModel(puzzleDate: day, currentDay: { today })
        game.startGame()
        solve(game)
        var meta = try XCTUnwrap(DailyMeta.load(key: game.metaKey))
        XCTAssertNotNil(meta.puzzleID)
        meta.puzzleID = "another puzzle"
        try defaults.set(JSONEncoder().encode(meta), forKey: game.metaKey)

        let fresh = RhymeAGramsViewModel(puzzleDate: day, currentDay: { today })
        XCTAssertFalse(fresh.started)
        XCTAssertFalse(fresh.finished)
        XCTAssertNil(StreakManager.finishTime(game: .rhymeAGrams, on: day))
        guard case .notStarted = StreakManager.puzzleStatus(game: .rhymeAGrams, day: "2027-01-01")
        else { return XCTFail("Old completion shown for a different puzzle") }
        XCTAssertNotNil(defaults.data(forKey: game.storageKey))

        // An older build saved no identity. Only a solution of this board is compatible.
        meta.puzzleID = nil
        try defaults.set(JSONEncoder().encode(meta), forKey: game.metaKey)
        XCTAssertTrue(try XCTUnwrap(DailyMeta.load(key: game.metaKey)).finished)
        var other = RhymeAGramsState()
        other.answers = ["BIKE", "HIKE", "LIKE", "PIKE"]
        try defaults.set(JSONEncoder().encode(other), forKey: game.storageKey)
        XCTAssertNil(DailyMeta.load(key: game.metaKey))
        XCTAssertNil(StreakManager.finishTime(game: .rhymeAGrams, on: day))
    }

    func testMidnightBeforeSubmitMakesFinishPracticeEvenWithoutRefresh() {
        var today = day
        let game = RhymeAGramsViewModel(puzzleDate: today, currentDay: { today })
        game.startGame()
        today = PuzzleDay.addDays(1, to: today)
        solve(game)
        XCTAssertTrue(game.finished)
        XCTAssertFalse(game.countsTowardStats)
        XCTAssertNil(StreakManager.finishTime(game: .rhymeAGrams, on: day))
        let archived = RhymeAGramsViewModel(puzzleDate: day, countsTowardStats: false, currentDay: { today })
        XCTAssertTrue(archived.finished)
        XCTAssertEqual(archived.answers, game.answers)
    }

    func testUnfinishedDailyContinuesAsPracticeOnceAndClearSticks() throws {
        var today = day
        let game = RhymeAGramsViewModel(puzzleDate: day, currentDay: { today })
        game.startGame()
        game.typeKey("D")
        game.pause()
        let original = try XCTUnwrap(UserDefaults.standard.data(forKey: game.storageKey))
        today = PuzzleDay.addDays(1, to: today)
        let practice = RhymeAGramsViewModel(puzzleDate: day, countsTowardStats: false, currentDay: { today })
        XCTAssertTrue(practice.started)
        XCTAssertEqual(practice.answers, game.answers)
        XCTAssertEqual(practice.elapsedTime, game.elapsedTime)
        practice.clearGame()
        let reopened = RhymeAGramsViewModel(puzzleDate: day, countsTowardStats: false, currentDay: { today })
        XCTAssertEqual(reopened.answers[0], "")
        XCTAssertEqual(UserDefaults.standard.data(forKey: game.storageKey), original)
        guard case .inProgress(let elapsed) = StreakManager.puzzleStatus(game: .rhymeAGrams, day: "2027-01-01")
        else { return XCTFail("Expected practice status") }
        XCTAssertEqual(elapsed, 0)
    }

    func testInterruptedDragPreservesBoardAndInputThenSamplesDiagoneFinish() throws {
        var now = ContinuousClock.now
        let game = GameViewModel(puzzleDate: day, countsTowardStats: false)
        game.clockNow = { now }
        game.startGame()
        for (piece, target) in zip(game.engine.state.pieces, game.engine.state.targets) {
            XCTAssertTrue(game.handleDrop(pieceId: piece.id, onto: target.id))
        }
        game.typeKey("S")
        let initial = game.engine.state
        game.beginDraggingFromBoard(targetId: "d_len1_a", fingerGlobal: .zero)
        now += .milliseconds(275)
        game.pause()
        XCTAssertEqual(game.engine.state, initial)
        XCTAssertNil(game.draggingPieceId)
        XCTAssertNil(game.dragSourceTargetId)
        XCTAssertTrue(game.showMainInput)
        let reopened = GameViewModel(puzzleDate: day, countsTowardStats: false)
        XCTAssertEqual(reopened.engine.state, initial)
        reopened.clockNow = { now }
        reopened.resume()
        now += .milliseconds(385)
        for letter in "TRIKE" { reopened.typeKey(String(letter)) }
        XCTAssertTrue(reopened.finished)
        XCTAssertEqual(reopened.finishTime, 0.66, accuracy: 0.00001)
    }

    func testMoveNeverDuplicatesAPieceAndIncompatibleSavesAreRejected() throws {
        let game = GameViewModel(puzzleDate: day, countsTowardStats: false)
        game.startGame()
        XCTAssertTrue(game.handleDrop(pieceId: "p1", onto: "d_len1_a"))
        XCTAssertTrue(game.handleDrop(pieceId: "p1", onto: "d_len1_b"))
        XCTAssertEqual(game.engine.state.targets.filter { $0.pieceId == "p1" }.map(\.id), ["d_len1_b"])
        XCTAssertFalse(game.restoreGameState(from: try JSONEncoder().encode(GameEngine(puzzleDate: PuzzleDay.addDays(1, to: day)).state)))
        var malformed = game.engine.state
        malformed.mainDiagonal.value = []
        XCTAssertFalse(game.engine.restore(malformed))
        malformed = game.engine.state
        malformed.targets[0].pieceId = "p1"
        XCTAssertFalse(game.engine.restore(malformed))
        game.pause()
    }

    private func solve(_ game: RhymeAGramsViewModel) {
        for letter in game.puzzle.solutions.joined() { game.typeKey(String(letter)) }
    }
}
