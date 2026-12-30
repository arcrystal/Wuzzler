import Foundation

/// A solve belongs to the player who started it, or to an unclaimed guest.
/// Device-wide puzzle statistics never supply another player's sweep or streak.
@MainActor
final class GameCenterProgress {
    typealias Submitter = (PendingLeaderboardScore, String) async -> Bool
    typealias Reporter = ([WuzzlerAchievement], String) async -> Bool

    private struct History: Codable {
        // Only the last 30 days are needed to award the longest streak.
        var times: [String: [String: TimeInterval]] = [:]
        var earned: Set<WuzzlerAchievement> = []
        var reported: Set<WuzzlerAchievement> = []
        var submitted: [String: Int] = [:]

        mutating func record(_ game: GameType, time: TimeInterval, day: Date) {
            let key = PuzzleDay.storageKey(for: day)
            let best = min(times[key]?[game.rawValue] ?? time, time)
            times[key, default: [:]][game.rawValue] = best
            earned.formUnion([.firstSolve, .firstSolve(for: game)])
            if times[key]?.count == GameType.allCases.count { earned.insert(.firstDailySweep) }
        }

        mutating func updateStreaks(through today: Date) {
            let cutoff = PuzzleDay.storageKey(for: PuzzleDay.addDays(-29, to: today))
            times = times.filter { $0.key >= cutoff }
            for game in GameType.allCases {
                var streak = 0
                for offset in 0..<30 {
                    let day = PuzzleDay.storageKey(for: PuzzleDay.addDays(-offset, to: today))
                    guard times[day]?[game.rawValue] != nil else { break }
                    streak += 1
                }
                if streak >= 7 { earned.insert(.streak7) }
                if streak >= 14 { earned.insert(.streak14) }
                if streak >= 30 { earned.insert(.streak30) }
            }
        }

        func scores(for today: Date) -> [PendingLeaderboardScore] {
            let key = PuzzleDay.storageKey(for: today)
            guard let daily = times[key] else { return [] }
            var boards: [WuzzlerLeaderboard: TimeInterval] = [:]
            for game in GameType.allCases {
                boards[.daily(for: game)] = daily[game.rawValue]
            }
            if boards.count == GameType.allCases.count { boards[.sweepDaily] = boards.values.reduce(0, +) }
            return WuzzlerLeaderboard.allCases.compactMap { board in
                guard let time = boards[board], time.isFinite, time > 0 else { return nil }
                let entry = PendingLeaderboardScore(
                    leaderboardID: board.rawValue, score: SolveTime.centiseconds(from: time),
                    context: PuzzleDay.leaderboardContext(for: today), dayKey: key
                )
                guard entry.score > 0, entry.score < (submitted[entry.coalescingKey] ?? Int.max) else { return nil }
                return entry
            }
        }
    }

    private let defaults: UserDefaults
    private let playerID: () -> String?
    private let today: () -> Date
    private let submit: Submitter
    private let report: Reporter
    private var flushing: Set<String> = []
    private var needsAnotherPass: Set<String> = []

    init(defaults: UserDefaults = .standard, playerID: @escaping () -> String?,
         today: @escaping () -> Date = { PuzzleDay.today },
         submit: @escaping Submitter, report: @escaping Reporter) {
        self.defaults = defaults
        self.playerID = playerID
        self.today = today
        self.submit = submit
        self.report = report
    }

    private func key(_ player: String?) -> String {
        // Legacy v1 queues have no owner. Never claim them for the next login.
        "game_center_progress_v2." + (player.map { "player.\($0)" } ?? "guest")
    }

    private func history(_ player: String?) -> History {
        guard let data = defaults.data(forKey: key(player)),
              let history = try? JSONDecoder().decode(History.self, from: data) else { return History() }
        return history
    }

    private func save(_ history: History, for player: String?) {
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: key(player))
        }
    }

    var hasGuestResults: Bool { !history(nil).earned.isEmpty }

    func record(game: GameType, time: TimeInterval, date: Date, startedBy owner: String?) {
        let day = today()
        guard date >= PuzzleDay.firstDay, PuzzleDay.startOfDay(for: date) == day, time.isFinite, time > 0,
              owner == nil || owner == playerID() else { return }
        var state = history(owner)
        state.record(game, time: time, day: day)
        state.updateStreaks(through: day)
        save(state, for: owner)
    }

    /// Only an explicit choice for this exact signed-in player can claim guest
    /// results. Declining keeps the device's game saves and statistics intact.
    func resolveGuestResults(for player: String, importResults: Bool) {
        guard player == playerID() else { return }
        if importResults {
            let guest = history(nil)
            var state = history(player)
            for (key, times) in guest.times {
                guard let day = PuzzleDay.date(fromStorageKey: key) else { continue }
                for (name, time) in times {
                    if let game = GameType(rawValue: name) {
                        state.record(game, time: time, day: day)
                    }
                }
            }
            state.earned.formUnion(guest.earned)
            state.updateStreaks(through: today())
            save(state, for: player)
        }
        defaults.removeObject(forKey: key(nil))
    }

    func pendingScores(for player: String) -> [PendingLeaderboardScore] {
        history(player).scores(for: today())
    }

    func pendingAchievements(for player: String) -> Set<WuzzlerAchievement> {
        let state = history(player)
        return state.earned.subtracting(state.reported)
    }

    func flush() async {
        guard let player = playerID() else { return }
        guard flushing.insert(player).inserted else {
            needsAnotherPass.insert(player)
            return
        }
        defer {
            flushing.remove(player)
            needsAnotherPass.remove(player)
        }
        repeat {
            needsAnotherPass.remove(player)
            for score in pendingScores(for: player) {
                guard !Task.isCancelled, player == playerID() else { return }
                guard score.isCurrent(on: today()), await submit(score, player) else { continue }
                guard player == playerID() else { return }
                // A second finish can arrive while GameKit is suspended. Always
                // acknowledge against the latest store, never an old snapshot.
                var latest = history(player)
                latest.submitted = latest.submitted.filter { $0.key.hasSuffix("|\(score.dayKey)") }
                latest.submitted[score.coalescingKey] = score.score
                save(latest, for: player)
                NotificationCenter.default.post(name: .gameCenterRankingsDidChange, object: nil)
            }
            guard !Task.isCancelled, player == playerID() else { return }
            let pending = pendingAchievements(for: player)
            if !pending.isEmpty, await report(Array(pending), player), player == playerID() {
                var latest = history(player)
                latest.reported.formUnion(pending)
                save(latest, for: player)
            }
        } while needsAnotherPass.contains(player) && playerID() == player
    }
}

extension Notification.Name {
    static let gameCenterRankingsDidChange = Notification.Name("GameCenterRankingsDidChange")
}
