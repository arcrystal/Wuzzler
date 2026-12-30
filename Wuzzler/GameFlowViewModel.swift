import Foundation
import SwiftUI
import Combine
import UIKit

/// Base view model for all Wuzzler games. Contains shared lifecycle logic
/// (timer, DailyMeta persistence, start/pause/resume/clear, win/incorrect
/// feedback sequences). Subclasses override template methods to plug in
/// game-specific behaviour.
@MainActor
class GameFlowViewModel: ObservableObject {
    // MARK: - Shared Published State
    @Published var started: Bool = false
    @Published var finished: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var finishTime: TimeInterval = 0
    @Published var winWaveTrigger: Int = 0
    @Published var shakeTrigger: Int = 0
    @Published var showIncorrectFeedback: Bool = false

    // MARK: - Shared Private State
    private var timerCancellable: AnyCancellable?
    private var activeSince: ContinuousClock.Instant?
    private var accumulated: TimeInterval = 0
    private var saveWorkItem: DispatchWorkItem?
    private var playerAtStart: String?
    private let puzzleID: String?
    private let currentDay: () -> Date
    var clockNow: () -> ContinuousClock.Instant = { .now }

    // MARK: - Required Subclass Properties
    let storageKeyPrefix: String
    let gameType: GameType
    let puzzleDate: Date
    @Published private(set) var countsTowardStats: Bool

    /// Exact time from wave trigger to last bounce settling.
    /// Subclasses should compute this from their animation parameters.
    open var winAnimationDuration: TimeInterval { 1.0 }

    /// Time from start of win sequence to when the haptic fires (last letter bounce).
    /// Defaults to winAnimationDuration; Diagone overrides with its own timing.
    open var hapticDelay: TimeInterval { winAnimationDuration }

    var puzzleDateString: String {
        PuzzleDay.storageKey(for: puzzleDate)
    }

    private var persistencePrefix: String {
        countsTowardStats ? storageKeyPrefix : "\(storageKeyPrefix)_practice"
    }

    var storageKey: String { "\(persistencePrefix)_state_\(puzzleDateString)" }

    // MARK: - DailyMeta Persistence

    var metaKey: String {
        "\(persistencePrefix)_meta_\(puzzleDateString)"
    }

    private func saveDailyMeta() {
        let meta = DailyMeta(started: started, finished: finished, elapsedTime: elapsedTime,
                             finishTime: finishTime, lastUpdated: Date(), isPractice: !countsTowardStats,
                             puzzleID: puzzleID, playerAtStart: playerAtStart)
        if let data = try? JSONEncoder().encode(meta) {
            UserDefaults.standard.set(data, forKey: metaKey)
        }
    }

    init(storageKeyPrefix: String, gameType: GameType, puzzleDate: Date,
         countsTowardStats: Bool? = nil, currentDay: @escaping () -> Date = { PuzzleDay.today }) {
        self.storageKeyPrefix = storageKeyPrefix
        self.gameType = gameType
        self.puzzleDate = PuzzleDay.startOfDay(for: puzzleDate)
        self.puzzleID = PuzzleContentService.shared.manifest()?.identity(for: gameType, on: puzzleDate)
        self.currentDay = currentDay
        self.countsTowardStats = (countsTowardStats ?? true) && PuzzleDay.startOfDay(for: puzzleDate) == currentDay()

        // Seed practice once from an unfinished daily. Keep the original daily
        // record intact for history, including after clearing or solving practice.
        if !self.countsTowardStats, self.puzzleDate < currentDay(),
           DailyMeta.load(key: metaKey) == nil,
           var daily = DailyMeta.load(key: "\(storageKeyPrefix)_meta_\(puzzleDateString)"),
           daily.started, !daily.finished {
            let stateKey = "\(storageKeyPrefix)_state_\(puzzleDateString)"
            daily.isPractice = true
            daily.playerAtStart = nil
            UserDefaults.standard.set(UserDefaults.standard.data(forKey: stateKey), forKey: storageKey)
            UserDefaults.standard.set(try? JSONEncoder().encode(daily), forKey: metaKey)
        }

        if let meta = DailyMeta.load(key: metaKey) {
            started = meta.started
            finished = meta.finished
            elapsedTime = meta.elapsedTime
            finishTime = meta.finishTime
            playerAtStart = meta.playerAtStart
        }
    }

    /// Eligibility can only change from daily to practice during a session.
    @discardableResult
    func refreshEligibility() -> Bool {
        guard countsTowardStats, !finished, puzzleDate != currentDay() else { return false }
        countsTowardStats = false
        playerAtStart = nil
        return true
    }

    // MARK: - Template Methods (override in subclasses)

    /// Called after the game transitions to started state. Reset engine, select first slot, etc.
    open func onStartGame() {}
    /// Called when the user clears the game. Reset engine and game-specific state.
    open func onClearGame() {}
    /// Called when the game is paused. Optional.
    open func onPause() {}
    /// Called when the game is resumed. Optional.
    open func onResume() {}
    /// Return true if all inputs are filled AND the engine reports solved.
    open func checkGameSolved() -> Bool { false }
    /// Called after an incorrect submission. Game-specific cleanup (e.g. clear final answer).
    open func onIncorrectAttempt() {}
    /// Encode game engine state for persistence.
    open func encodeGameState() -> Data? { nil }
    /// Restore game engine state from persisted data. Return true if successful.
    open func restoreGameState(from data: Data) -> Bool { false }

    // MARK: - Shared Game Lifecycle

    func startGame() {
        guard !started else { return }
        refreshEligibility()
        started = true
        elapsedTime = 0
        playerAtStart = countsTowardStats ? GameCenterService.shared.authenticatedPlayerID : nil
        onStartGame()
        saveState()
        startTimer()
    }

    func pause() {
        guard started, !finished else { return }
        stopTimer()
        refreshEligibility()
        onPause()
        saveState()
    }

    func resume() {
        guard started, !finished else { return }
        refreshEligibility()
        onResume()
        startTimer()
    }

    func clearGame() {
        guard !finished || !countsTowardStats else { return }
        stopTimer()
        refreshEligibility()
        // A reset clears the board, never the clock for a ranked attempt.
        if !countsTowardStats { elapsedTime = 0 }
        finished = false
        finishTime = 0
        showIncorrectFeedback = false
        onClearGame()
        saveState()
    }

    func submitAnswer() {
        guard started, !finished, activeSince != nil else { return }
        guard checkGameSolved() else {
            triggerIncorrectFeedback()
            onIncorrectAttempt()
            return
        }

        stopTimer()
        refreshEligibility()
        finished = true
        finishTime = elapsedTime
        saveState()
        if countsTowardStats {
            GameCenterService.shared.recordSolve(game: gameType, time: finishTime,
                                                 date: puzzleDate, startedBy: playerAtStart)
        }
        runWinSequence()
    }

    // MARK: - Win Sequence

    open func runWinSequence() {
        if UIAccessibility.isReduceMotionEnabled {
            Haptics.notify(.success)
            return
        }
        // Defer to next run loop so SwiftUI has time to mount the game
        // view when replaying from the hub (showHub toggles first).
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.winWaveTrigger &+= 1
            DispatchQueue.main.asyncAfter(deadline: .now() + self.hapticDelay) {
                Haptics.notify(.success)
            }
        }
    }

    // MARK: - Incorrect Feedback

    func triggerIncorrectFeedback() {
        Haptics.notify(.warning)
        withAnimation(.easeIn(duration: 0.12)) {
            if !UIAccessibility.isReduceMotionEnabled { shakeTrigger += 1 }
            showIncorrectFeedback = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            withAnimation(.easeOut(duration: 0.2)) {
                self?.showIncorrectFeedback = false
            }
        }
    }

    // MARK: - Timer

    var elapsedTimeString: String {
        if finished { return SolveTime.formatted(finishTime) }
        let t = elapsedTime
        let minutes = Int(t) / 60
        let seconds = Int(t) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func startTimer() {
        guard activeSince == nil else { return }
        accumulated = elapsedTime
        activeSince = clockNow()
        timerCancellable = Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                let previous = Int(self.elapsedTime / 5)
                self.sampleTimer()
                if previous != Int(self.elapsedTime / 5) {
                    self.refreshEligibility()
                    self.saveDailyMeta()
                }
            }
    }

    // The display timer never determines a score. Account for every fraction
    // of each active interval, even when paused before the first tick.
    private func sampleTimer() {
        guard let activeSince else { return }
        let duration = activeSince.duration(to: clockNow()).components
        elapsedTime = accumulated + max(0, Double(duration.seconds) + Double(duration.attoseconds) / 1e18)
    }

    private func stopTimer() {
        sampleTimer()
        activeSince = nil
        timerCancellable?.cancel()
        timerCancellable = nil
    }

    // MARK: - State Persistence

    func saveState() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        refreshEligibility()
        sampleTimer()
        if let data = encodeGameState() {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        saveDailyMeta()
    }

    func loadSavedState() -> Data? {
        UserDefaults.standard.data(forKey: storageKey)
    }

    func debouncedSave() {
        saveWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.saveState()
        }
        saveWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: workItem)
    }
}
