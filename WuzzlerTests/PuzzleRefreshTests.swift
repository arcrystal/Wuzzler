import XCTest
@testable import Wuzzler

@MainActor
final class PuzzleRefreshTests: XCTestCase {
    func testForegroundReconnectAndMidnightRefreshWithNoConcurrentDownloads() async throws {
        var day = PuzzleDay.firstDay
        var sessionCount = 0
        var downloadCount = 0
        let first = expectation(description: "First download")
        let followup = expectation(description: "Coalesced follow-up")
        let rolledOver = expectation(forNotification: .puzzleDayDidChange, object: nil)
        var resumeDownload: CheckedContinuation<Void, Never>?
        let lifecycle = PuzzleRefreshController(today: { day }, refreshContent: {
            downloadCount += 1
            if downloadCount == 1 {
                await withCheckedContinuation { resumeDownload = $0; first.fulfill() }
            } else {
                followup.fulfill()
            }
        }, refreshSession: { sessionCount += 1 }, observeNetwork: false)
        lifecycle.setActive(true)
        await fulfillment(of: [first], timeout: 2)
        lifecycle.networkChanged(connected: true)
        lifecycle.networkChanged(connected: false)
        lifecycle.networkChanged(connected: true)
        XCTAssertEqual(sessionCount, 2)
        day = PuzzleDay.addDays(1, to: day)
        lifecycle.refresh()
        XCTAssertEqual(sessionCount, 3)
        XCTAssertEqual(downloadCount, 1)
        try XCTUnwrap(resumeDownload).resume()
        await fulfillment(of: [followup, rolledOver], timeout: 2)
        XCTAssertEqual(downloadCount, 2)
        lifecycle.setActive(false)
        lifecycle.networkChanged(connected: false)
        lifecycle.networkChanged(connected: true)
        XCTAssertEqual(sessionCount, 3)
    }
}
