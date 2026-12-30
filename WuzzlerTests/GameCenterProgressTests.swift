import XCTest
@testable import Wuzzler

@MainActor
final class GameCenterProgressTests: XCTestCase {
    private final class Session {
        var player: String? = "A"
        var day = PuzzleDay.firstDay
        var submitted: [PendingLeaderboardScore] = []
        var reported: [[WuzzlerAchievement]] = []
        var online = true
    }

    private func service(_ session: Session, defaults: UserDefaults,
                         submit: GameCenterProgress.Submitter? = nil,
                         report: GameCenterProgress.Reporter? = nil) -> GameCenterProgress {
        GameCenterProgress(defaults: defaults, playerID: { session.player }, today: { session.day },
            submit: submit ?? { score, _ in
                session.submitted.append(score)
                return session.online
            }, report: report ?? { awards, _ in
                session.reported.append(awards)
                return session.online
            })
    }

    private func isolatedDefaults() throws -> UserDefaults {
        let name = "progress-\(UUID())"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func testGuestImportRequiresConsentForExactPlayerAndOnlyOnce() async throws {
        let session = Session()
        session.player = nil
        let store = service(session, defaults: try isolatedDefaults())
        store.record(game: .diagone, time: 12.34, date: session.day, startedBy: nil)
        XCTAssertTrue(store.hasGuestResults)
        session.player = "B"
        store.resolveGuestResults(for: "A", importResults: true)
        await store.flush()
        XCTAssertTrue(session.submitted.isEmpty && session.reported.isEmpty)
        store.resolveGuestResults(for: "B", importResults: true)
        await store.flush()
        await store.flush()
        XCTAssertFalse(store.hasGuestResults)
        XCTAssertEqual(session.submitted.map(\.score), [1234])
        XCTAssertEqual(Set(session.reported.flatMap { $0 }), [.firstSolve, .firstDiagone])
        store.record(game: .tumblePuns, time: 45, date: session.day, startedBy: nil)
        store.resolveGuestResults(for: "B", importResults: false)
        await store.flush()
        XCTAssertFalse(store.hasGuestResults)
        XCTAssertEqual(session.submitted.count, 1)
    }

    func testOfflineResultsArePersistedBeforeFlushAndCoalesced() async throws {
        let session = Session()
        let defaults = try isolatedDefaults()
        let store = service(session, defaults: defaults)
        for time in [24.0, 22, 23] {
            store.record(game: .diagone, time: time, date: session.day, startedBy: "A")
        }
        session.online = false
        let reopened = service(session, defaults: defaults)
        await reopened.flush()
        XCTAssertEqual(reopened.pendingScores(for: "A").map(\.score), [2200])
        XCTAssertEqual(reopened.pendingAchievements(for: "A"), [.firstSolve, .firstDiagone])
        session.online = true
        await reopened.flush()
        XCTAssertEqual(session.submitted.map(\.score), [2200, 2200])
        XCTAssertTrue(reopened.pendingScores(for: "A").isEmpty)
        XCTAssertTrue(reopened.pendingAchievements(for: "A").isEmpty)
    }

    func testMidnightExpiresScoresButKeepsEarnedAchievements() async throws {
        let session = Session()
        let store = service(session, defaults: try isolatedDefaults())
        let oldDay = session.day
        store.record(game: .diagone, time: 12, date: oldDay, startedBy: "A")
        session.day = PuzzleDay.addDays(1, to: oldDay)
        store.record(game: .tumblePuns, time: 5, date: oldDay, startedBy: "A")
        await store.flush()
        XCTAssertTrue(session.submitted.isEmpty)
        XCTAssertEqual(Set(session.reported.flatMap { $0 }), [.firstSolve, .firstDiagone])
    }

    func testSignOutDuringUploadKeepsOwnerAndSeparatesOtherPlayer() async throws {
        let session = Session()
        let defaults = try isolatedDefaults()
        let store = service(session, defaults: defaults, submit: { _, _ in session.player = nil; return true })
        store.record(game: .diagone, time: 12, date: session.day, startedBy: "A")
        await store.flush()
        XCTAssertTrue(session.reported.isEmpty)
        session.player = "B"
        let second = service(session, defaults: defaults)
        second.record(game: .diagone, time: 33, date: session.day, startedBy: "A")
        await second.flush()
        XCTAssertTrue(session.submitted.isEmpty)
        second.record(game: .diagone, time: 31, date: session.day, startedBy: "B")
        await second.flush()
        XCTAssertEqual(session.submitted.map(\.score), [3100])
        XCTAssertEqual(second.pendingScores(for: "A").map(\.score), [1200])
        session.player = "A"
        await second.flush()
        XCTAssertEqual(session.submitted.map(\.score), [3100, 1200])
        XCTAssertEqual(session.reported.count, 2)
    }

    func testNewFinishDuringUploadSurvivesOldAcknowledgment() async throws {
        let session = Session()
        var suspended: CheckedContinuation<Bool, Never>?
        let started = expectation(description: "First score in flight")
        let store = service(session, defaults: try isolatedDefaults(), submit: { score, _ in
            session.submitted.append(score)
            if session.submitted.count == 1 {
                return await withCheckedContinuation { suspended = $0; started.fulfill() }
            }
            return false
        })
        store.record(game: .diagone, time: 12, date: session.day, startedBy: "A")
        let first = Task { await store.flush() }
        await fulfillment(of: [started], timeout: 3)
        store.record(game: .rhymeAGrams, time: 13, date: session.day, startedBy: "A")
        await store.flush()
        try XCTUnwrap(suspended).resume(returning: true)
        await first.value
        XCTAssertEqual(session.submitted.map(\.score), [1200, 1300])
        XCTAssertEqual(store.pendingScores(for: "A").map(\.score), [1300])
    }

    func testAchievementAcknowledgmentCannotDropNewAwardsOrCrossAccounts() async throws {
        let session = Session()
        let defaults = try isolatedDefaults()
        let other = service(session, defaults: defaults)
        let store = service(session, defaults: defaults, report: { _, _ in
            other.record(game: .rhymeAGrams, time: 15, date: session.day, startedBy: "A")
            return true
        })
        store.record(game: .diagone, time: 12, date: session.day, startedBy: "A")
        await store.flush()
        XCTAssertEqual(store.pendingAchievements(for: "A"), [.firstRhymeAGrams])
        let switched = service(session, defaults: defaults, report: { _, _ in session.player = "B"; return true })
        await switched.flush()
        XCTAssertEqual(store.pendingAchievements(for: "A"), [.firstRhymeAGrams])
        XCTAssertTrue(store.pendingAchievements(for: "B").isEmpty)
    }

    func testSweepAndStreakOnlyUseOnePlayersOwnResults() throws {
        let session = Session()
        let store = service(session, defaults: try isolatedDefaults())
        for _ in 0..<6 {
            store.record(game: .diagone, time: 10, date: session.day, startedBy: "A")
            session.day = PuzzleDay.addDays(1, to: session.day)
        }
        store.record(game: .rhymeAGrams, time: 20, date: session.day, startedBy: "A")
        store.record(game: .tumblePuns, time: 30, date: session.day, startedBy: "A")
        session.player = "B"
        store.record(game: .diagone, time: 10, date: session.day, startedBy: "B")
        XCTAssertEqual(store.pendingAchievements(for: "B"), [.firstSolve, .firstDiagone])
        XCTAssertEqual(store.pendingScores(for: "B").count, 1)
        session.player = "A"
        store.record(game: .diagone, time: 10, date: session.day, startedBy: "A")
        XCTAssertTrue(store.pendingAchievements(for: "A").isSuperset(of: [.streak7, .firstDailySweep]))
        XCTAssertEqual(store.pendingScores(for: "A").map(\.score), [1000, 2000, 3000, 6000])
    }

    func testOnlyTheCurrentUTCOccurrenceIsEligible() {
        let day = PuzzleDay.firstDay
        let midnight = PuzzleDay.addDays(1, to: day)
        for (start, duration, now, eligible) in [
            (day, 86_400.0, day, true), (day, 86_400.0, midnight.addingTimeInterval(-0.01), true),
            (day, 86_400.0, midnight, false), (midnight, 86_400.0, midnight, false),
            (day, 3600.0, day, false), (day.addingTimeInterval(-1), 86_400.0, day, false)
        ] {
            XCTAssertEqual(LeaderboardService.isActiveOccurrence(start: start, duration: duration, day: day, now: now), eligible)
        }
        XCTAssertFalse(LeaderboardService.isActiveOccurrence(start: nil, duration: 86_400, day: day, now: day))
    }
}
