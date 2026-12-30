import Foundation
import Combine
import Network

/// Keeps the UI on the UTC puzzle day even while offline. A foreground or
/// network transition during a download requests one follow-up refresh.
@MainActor
final class PuzzleRefreshController: ObservableObject {
    private let monitor = NWPathMonitor()
    private var connected: Bool?
    private var isActive = false
    private var displayedDay = PuzzleDay.today
    private var midnightTask: Task<Void, Never>?
    private var refreshing = false
    private var refreshAgain = false
    private let today: () -> Date
    private let refreshContent: () async -> Void
    private let refreshSession: @MainActor () -> Void

    init(
        today: @escaping () -> Date = { PuzzleDay.today },
        refreshContent: @escaping () async -> Void = {
            await PuzzleContentService.shared.refresh()
            PuzzleContentService.shared.logMissingTodayPuzzles()
        },
        refreshSession: @escaping @MainActor () -> Void = { GameCenterService.shared.refreshSession() },
        observeNetwork: Bool = true
    ) {
        self.today = today
        self.displayedDay = today()
        self.refreshContent = refreshContent
        self.refreshSession = refreshSession
        if observeNetwork && !SecurityPolicy.usesUITestSchedule {
            monitor.pathUpdateHandler = { [weak self] path in
                let available = path.status == .satisfied
                Task { @MainActor in self?.networkChanged(connected: available) }
            }
            monitor.start(queue: DispatchQueue(label: "Wuzzler.connectivity"))
        }
    }

    deinit {
        monitor.cancel()
        midnightTask?.cancel()
    }

    func networkChanged(connected: Bool) {
        let reconnected = self.connected == false && connected
        self.connected = connected
        if reconnected { refresh() }
    }

    func setActive(_ active: Bool) {
        isActive = active
        if active { refresh() } else { midnightTask?.cancel() }
    }

    func refresh() {
        guard isActive else { return }
        let current = today()
        if current != displayedDay {
            displayedDay = current
            NotificationCenter.default.post(name: .puzzleDayDidChange, object: nil)
            NotificationCenter.default.post(name: .gameProgressDidChange, object: nil)
        }
        midnightTask?.cancel()
        let nextMidnight = PuzzleDay.addDays(1, to: Date())
        midnightTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, nextMidnight.timeIntervalSinceNow)))
            } catch { return }
            self?.refresh()
        }

        refreshSession()
        NotificationCenter.default.post(name: .gameCenterRankingsDidChange, object: nil)
        if refreshing {
            refreshAgain = true
            return
        }
        refreshing = true
        Task {
            repeat {
                refreshAgain = false
                await refreshContent()
            } while refreshAgain && isActive
            refreshing = false
        }
    }
}
