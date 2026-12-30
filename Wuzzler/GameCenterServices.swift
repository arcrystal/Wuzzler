import SwiftUI
@preconcurrency import GameKit
import UIKit

struct GameCenterPresentation: Identifiable {
    let id = UUID()
    let viewController: UIViewController
}

struct GameCenterControllerPresenter: UIViewControllerRepresentable {
    let viewController: UIViewController

    func makeUIViewController(context: Context) -> UIViewController {
        viewController
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

enum GameCenterAuthState: Equatable {
    case idle
    case authenticating
    case authenticated
    case unauthenticated(String)
}

@MainActor
final class GameCenterService: NSObject, ObservableObject {
    static let shared = GameCenterService()

    @Published var authState: GameCenterAuthState = .idle
    @Published var localPlayer: GKLocalPlayer = .local
    @Published var presentation: GameCenterPresentation?
    @Published var friends: [GKPlayer] = []
    @Published var friendsAuthorizationStatus: GKFriendsAuthorizationStatus?
    @Published var friendsErrorMessage: String?

    struct GuestImport: Identifiable {
        let id: String
        let name: String
    }

    @Published private(set) var signedInPlayerID: String?
    @Published var guestImport: GuestImport?
    private lazy var progress = GameCenterProgress(
        playerID: { Self.currentPlayerID },
        submit: { score, player in await LeaderboardService.submit(score, for: player) },
        report: { achievements, player in await Self.report(achievements, for: player) }
    )
    private var accessPointRequestedVisible = true

    private lazy var dashboardDelegate = GameCenterDelegateProxy { [weak self] in
        self?.presentation = nil
    }

    private var usesUITestAuthentication: Bool {
        SecurityPolicy.usesUITestAuthentication
    }

    private var usesUITestGuest: Bool {
        SecurityPolicy.usesUITestGuest
    }

    static var currentPlayerID: String? {
        guard !SecurityPolicy.usesUITestGuest, !SecurityPolicy.usesUITestAuthentication,
              GKLocalPlayer.local.isAuthenticated else { return nil }
        let id = GKLocalPlayer.local.gamePlayerID
        return id.isEmpty ? nil : id
    }

    var authenticatedPlayerID: String? { Self.currentPlayerID }

    var isAuthenticated: Bool {
        usesUITestAuthentication || (signedInPlayerID != nil && signedInPlayerID == authenticatedPlayerID)
    }

    func recordSolve(game: GameType, time: TimeInterval, date: Date, startedBy player: String?) {
        guard !usesUITestAuthentication, !usesUITestGuest else { return }
        progress.record(game: game, time: time, date: date, startedBy: player)
        retryPending()
    }

    func retryPending() {
        guard let player = authenticatedPlayerID else { return }
        if progress.hasGuestResults, guestImport?.id != player {
            guestImport = GuestImport(id: player, name: GKLocalPlayer.local.displayName)
        }
        Task { await progress.flush() }
    }

    func resolveGuestImport(_ request: GuestImport, share: Bool) {
        guard request.id == authenticatedPlayerID else { return }
        progress.resolveGuestResults(for: request.id, importResults: share)
        guestImport = nil
        retryPending()
    }

    private static func report(_ achievements: [WuzzlerAchievement], for player: String) async -> Bool {
        guard player == currentPlayerID else { return false }
        let reports = achievements.map { achievement in
            let report = GKAchievement(identifier: achievement.rawValue)
            report.percentComplete = 100
            report.showsCompletionBanner = true
            return report
        }
        do {
            try await GKAchievement.report(reports)
            return player == currentPlayerID
        } catch {
            return false
        }
    }

    func refreshSession() {
        guard !usesUITestAuthentication, !usesUITestGuest else { return }
        if signedInPlayerID != authenticatedPlayerID {
            handleAuthentication(viewController: nil, error: nil)
        } else {
            retryPending()
        }
    }

    func authenticate() {
        if usesUITestAuthentication {
            localPlayer = .local
            authState = .authenticated
            return
        }
        if usesUITestGuest {
            authState = .unauthenticated("Game Center is optional. Sign in to use friends, rankings, and achievements.")
            return
        }

        authState = .authenticating
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            Task { @MainActor in
                self?.handleAuthentication(viewController: viewController, error: error)
            }
        }
    }

    func retryAuthentication() {
        presentation = nil
        authenticate()
    }

    /// The system access point is useful on the app's browsing screens, but it
    /// floats above game content. Hide it while a puzzle is open so it cannot
    /// cover the board or intercept puzzle taps.
    func setAccessPointVisible(_ isVisible: Bool) {
        accessPointRequestedVisible = isVisible
        guard !usesUITestAuthentication, !usesUITestGuest else { return }
        GKAccessPoint.shared.isActive = isVisible && isAuthenticated
    }

    func refreshFriends() {
        guard let player = authenticatedPlayerID else { return }
        GKLocalPlayer.local.loadFriendsAuthorizationStatus { [weak self] status, error in
            Task { @MainActor in
                guard let self, self.authenticatedPlayerID == player, self.signedInPlayerID == player else { return }
                self.friendsAuthorizationStatus = status
                if let error {
                    self.friendsErrorMessage = error.localizedDescription
                }
                if status == .authorized {
                    self.loadFriends()
                } else {
                    self.friends = []
                }
            }
        }
    }

    func requestFriendsAccess() {
        guard let player = authenticatedPlayerID else { return }
        GKLocalPlayer.local.loadFriends { [weak self] friends, error in
            Task { @MainActor in
                guard let self, self.authenticatedPlayerID == player, self.signedInPlayerID == player else { return }
                if let error {
                    self.friendsErrorMessage = error.localizedDescription
                }
                self.friends = friends ?? []
                self.refreshFriends()
            }
        }
    }

    func showDashboard(state: GKGameCenterViewControllerState = .dashboard) {
        if usesUITestAuthentication { return }

        guard isAuthenticated else {
            authenticate()
            return
        }
        let controller = GKGameCenterViewController(state: state)
        controller.gameCenterDelegate = dashboardDelegate
        presentation = GameCenterPresentation(viewController: controller)
    }

    func showLeaderboard(_ leaderboard: WuzzlerLeaderboard, audience: LeaderboardAudience) {
        if usesUITestAuthentication { return }

        guard isAuthenticated else {
            authenticate()
            return
        }
        let scope: GKLeaderboard.PlayerScope = audience == .friends ? .friendsOnly : .global
        let controller = GKGameCenterViewController(
            leaderboardID: leaderboard.rawValue,
            playerScope: scope,
            timeScope: .allTime
        )
        controller.gameCenterDelegate = dashboardDelegate
        presentation = GameCenterPresentation(viewController: controller)
    }

    private func handleAuthentication(viewController: UIViewController?, error: Error?) {
        let player = authenticatedPlayerID
        if player != signedInPlayerID {
            friends = []
            friendsAuthorizationStatus = nil
            friendsErrorMessage = nil
            guestImport = nil
            signedInPlayerID = player
        }
        if let viewController {
            presentation = GameCenterPresentation(viewController: viewController)
            authState = .authenticating
            return
        }

        localPlayer = .local
        if player != nil {
            authState = .authenticated
            presentation = nil
            configureAccessPoint()
            refreshFriends()
            retryPending()
        } else {
            presentation = nil
            GKAccessPoint.shared.isActive = false
            friends = []
            friendsAuthorizationStatus = nil
            authState = .unauthenticated("Game Center is unavailable. You can keep playing as a guest.")
        }
    }

    private func configureAccessPoint() {
        GKAccessPoint.shared.location = .topTrailing
        setAccessPointVisible(accessPointRequestedVisible)
    }

    private func loadFriends() {
        guard let player = authenticatedPlayerID else { return }
        GKLocalPlayer.local.loadFriends { [weak self] friends, error in
            Task { @MainActor in
                guard let self, self.authenticatedPlayerID == player, self.signedInPlayerID == player else { return }
                if let error {
                    self.friendsErrorMessage = error.localizedDescription
                }
                self.friends = friends ?? []
            }
        }
    }
}

private final class GameCenterDelegateProxy: NSObject, GKGameCenterControllerDelegate {
    private let onFinish: @MainActor () -> Void

    init(onFinish: @escaping @MainActor () -> Void) {
        self.onFinish = onFinish
    }

    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        Task { @MainActor in
            onFinish()
        }
    }
}

enum WuzzlerLeaderboard: String, CaseIterable, Identifiable {
    case diagoneDaily = "wuzzler.diagone.daily"
    case rhymeagramsDaily = "wuzzler.rhymeagrams.daily"
    case tumblepunsDaily = "wuzzler.tumblepuns.daily"
    case sweepDaily = "wuzzler.sweep.daily"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .diagoneDaily: return "Diagone"
        case .rhymeagramsDaily: return "RhymeAGram"
        case .tumblepunsDaily: return "TumblePun"
        case .sweepDaily: return "Daily Sweep"
        }
    }

    static func daily(for game: GameType) -> WuzzlerLeaderboard {
        switch game {
        case .diagone: return .diagoneDaily
        case .rhymeAGrams: return .rhymeagramsDaily
        case .tumblePuns: return .tumblepunsDaily
        }
    }
}

enum LeaderboardAudience: String, CaseIterable, Identifiable {
    case friends
    case global

    var id: String { rawValue }

    var title: String {
        switch self {
        case .friends: return "Friends"
        case .global: return "Global"
        }
    }
}

struct LeaderboardRow: Identifiable {
    let id: String
    let rank: Int
    let playerName: String
    let formattedScore: String
    let isLocalPlayer: Bool
}

struct PendingLeaderboardScore: Codable, Hashable {
    let leaderboardID: String
    let score: Int
    let context: Int
    let dayKey: String

    var coalescingKey: String {
        "\(leaderboardID)|\(dayKey)"
    }
}

extension PendingLeaderboardScore {
    func isCurrent(on day: Date) -> Bool {
        score > 0 && WuzzlerLeaderboard(rawValue: leaderboardID) != nil &&
            dayKey == PuzzleDay.storageKey(for: day) && context == PuzzleDay.leaderboardContext(for: day)
    }
}

@MainActor
enum LeaderboardService {
    /// The four boards must all be daily UTC occurrences. A score's context
    /// is metadata and cannot direct a submission to a previous occurrence.
    nonisolated static func isActiveOccurrence(start: Date?, duration: TimeInterval, day: Date, now: Date) -> Bool {
        guard let start, start == PuzzleDay.startOfDay(for: day), duration == 86_400 else { return false }
        return now >= start && now < start.addingTimeInterval(duration)
    }

    private static func activeBoard(id: String, day: Date, player: String) async throws -> GKLeaderboard {
        let boards = try await GKLeaderboard.loadLeaderboards(IDs: [id])
        guard !Task.isCancelled, GameCenterService.currentPlayerID == player,
              let board = boards.first(where: { $0.baseLeaderboardID == id }),
              board.type == .recurring,
              isActiveOccurrence(start: board.startDate, duration: board.duration, day: day, now: Date())
        else { throw BoardError.unavailable }
        return board
    }

    static func submit(_ score: PendingLeaderboardScore, for player: String) async -> Bool {
        let day = PuzzleDay.today
        guard score.isCurrent(on: day), GameCenterService.currentPlayerID == player else { return false }
        do {
            let board = try await activeBoard(id: score.leaderboardID, day: day, player: player)
            guard !Task.isCancelled, GameCenterService.currentPlayerID == player,
                  score.isCurrent(on: Date()) else { return false }
            try await board.submitScore(score.score, context: score.context, player: GKLocalPlayer.local)
            return GameCenterService.currentPlayerID == player
        } catch {
            return false
        }
    }

    static func loadEntries(for leaderboard: WuzzlerLeaderboard, audience: LeaderboardAudience) async throws -> [LeaderboardRow] {
        let day = PuzzleDay.today
        guard let player = GameCenterService.currentPlayerID, day >= PuzzleDay.firstDay else { return [] }
        let board = try await activeBoard(id: leaderboard.rawValue, day: day, player: player)
        let scope: GKLeaderboard.PlayerScope = audience == .friends ? .friendsOnly : .global
        let (_, entries, _) = try await board.loadEntries(for: scope, timeScope: .allTime, range: NSRange(location: 1, length: 25))
        guard !Task.isCancelled, GameCenterService.currentPlayerID == player, day == PuzzleDay.today else { return [] }
        return entries.map { entry in
            LeaderboardRow(
                id: "\(entry.player.gamePlayerID)-\(entry.rank)",
                rank: entry.rank,
                playerName: entry.player.displayName,
                formattedScore: entry.formattedScore,
                isLocalPlayer: entry.player.gamePlayerID == player
            )
        }
    }

    private enum BoardError: LocalizedError {
        case unavailable
        var errorDescription: String? { "Today’s Game Center board is unavailable. Try again later." }
    }
}

enum WuzzlerAchievement: String, CaseIterable, Codable {
    case firstSolve = "wuzzler.achievement.first_solve"
    case firstDailySweep = "wuzzler.achievement.first_daily_sweep"
    case streak7 = "wuzzler.achievement.streak_7"
    case streak14 = "wuzzler.achievement.streak_14"
    case streak30 = "wuzzler.achievement.streak_30"
    case firstDiagone = "wuzzler.achievement.diagone_first_solve"
    case firstRhymeAGrams = "wuzzler.achievement.rhymeagrams_first_solve"
    case firstTumblePuns = "wuzzler.achievement.tumblepuns_first_solve"

    static func firstSolve(for game: GameType) -> WuzzlerAchievement {
        switch game {
        case .diagone: return .firstDiagone
        case .rhymeAGrams: return .firstRhymeAGrams
        case .tumblePuns: return .firstTumblePuns
        }
    }
}
