import XCTest
@testable import Wuzzler

final class DailyProgressTests: XCTestCase {
    override func setUp() {
        super.setUp()
        clearProgressDefaults()
    }

    override func tearDown() {
        clearProgressDefaults()
        super.tearDown()
    }

    func testPracticeSolvesDoNotCountTowardDailyProgress() {
        writeMeta(prefix: "diagone_practice", day: PuzzleDay.today, finished: true, finishTime: 10, isPractice: true)

        XCTAssertFalse(StreakManager.todayProgress().diagoneCompleted)
        XCTAssertNil(StreakManager.finishTime(game: .diagone, on: PuzzleDay.today))

        writeMeta(prefix: "diagone", day: PuzzleDay.today, finished: true, finishTime: 12, isPractice: false)

        XCTAssertTrue(StreakManager.todayProgress().diagoneCompleted)
        XCTAssertEqual(StreakManager.finishTime(game: .diagone, on: PuzzleDay.today), 12)
    }

    func testPersonalBestIgnoresPracticeSolves() {
        let yesterday = PuzzleDay.addDays(-1, to: PuzzleDay.today)
        writeMeta(prefix: "diagone_practice", day: yesterday, finished: true, finishTime: 5, isPractice: true)
        writeMeta(prefix: "diagone", day: yesterday, finished: true, finishTime: 14, isPractice: false)
        writeMeta(prefix: "diagone", day: PuzzleDay.today, finished: true, finishTime: 10, isPractice: false)

        XCTAssertEqual(StreakManager.personalBestTime(game: .diagone), 10)
    }

    func testPersonalBestUsesDisplayedCentiseconds() {
        let yesterday = PuzzleDay.addDays(-1, to: PuzzleDay.today)
        writeMeta(prefix: "diagone", day: yesterday, finished: true, finishTime: 10.004, isPractice: false)
        XCTAssertFalse(StreakManager.isPersonalBest(game: .diagone, time: 10.001))
        XCTAssertTrue(StreakManager.isPersonalBest(game: .diagone, time: 9.99))
    }

    func testDailySweepRequiresAllThreeCountedSolves() {
        writeMeta(prefix: "diagone", day: PuzzleDay.today, finished: true, finishTime: 11, isPractice: false)
        writeMeta(prefix: "rhymeagrams", day: PuzzleDay.today, finished: true, finishTime: 13, isPractice: false)

        XCTAssertNil(StreakManager.dailySweepFinishTimes(on: PuzzleDay.today))

        writeMeta(prefix: "tumblepuns", day: PuzzleDay.today, finished: true, finishTime: 17, isPractice: false)

        let times = StreakManager.dailySweepFinishTimes(on: PuzzleDay.today)
        XCTAssertEqual(times?[.diagone], 11)
        XCTAssertEqual(times?[.rhymeAGrams], 13)
        XCTAssertEqual(times?[.tumblePuns], 17)
        XCTAssertEqual(times?.values.reduce(0, +), 41)
    }

    @MainActor
    func testScoreConversionUsesCentiseconds() {
        XCTAssertEqual(SolveTime.centiseconds(from: 12.345), 1235)
        XCTAssertEqual(SolveTime.centiseconds(from: 0), 0)
        XCTAssertEqual(SolveTime.centiseconds(from: -4), 0)
        XCTAssertEqual(SolveTime.formatted(12.345), "0:12.35")
        XCTAssertEqual(SolveTime.formatted(59.999), "1:00.00")
        XCTAssertEqual(SolveTime.formatted(0.003), "0:00.01")
    }

    private func writeMeta(prefix: String, day: Date, finished: Bool, finishTime: TimeInterval, isPractice: Bool) {
        let meta = TestDailyMeta(
            started: true,
            finished: finished,
            elapsedTime: finishTime,
            finishTime: finishTime,
            lastUpdated: Date(),
            isPractice: isPractice
        )
        let key = "\(prefix)_meta_\(PuzzleDay.storageKey(for: day))"
        do {
            let data = try JSONEncoder().encode(meta)
            UserDefaults.standard.set(data, forKey: key)
        } catch {
            XCTFail("Failed to encode daily progress metadata: \(error)")
        }
    }

    private func clearProgressDefaults() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys {
            if key.hasPrefix("diagone") || key.hasPrefix("rhymeagrams") || key.hasPrefix("tumblepuns") {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
}

private struct TestDailyMeta: Codable {
    var started: Bool
    var finished: Bool
    var elapsedTime: TimeInterval
    var finishTime: TimeInterval
    var lastUpdated: Date
    var isPractice: Bool?
}
