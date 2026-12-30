import Foundation
import SwiftUI
import Combine
import UIKit

@MainActor
final class GameViewModel: GameFlowViewModel {
    @Published private(set) var engine: GameEngine
    @Published public var dragHoverTargetId: String? = nil
    @Published public var showMainInput: Bool = false
    @Published public var mainInput: [String] = Array(repeating: "", count: 6)
    @Published public var draggingPieceId: String? = nil
    @Published public var fadingPanePieceIds: Set<String> = []
    @Published public var dragSourceTargetId: String? = nil

    var dragGlobalLocation: CGPoint? = nil
    var boardDragAnchorFraction: CGPoint = CGPoint(x: 0.5, y: 0.5)
    var boardFrameGlobal: CGRect = .zero
    var chipTrayFrameGlobal: CGRect = .zero
    let dragPositionDidChange = PassthroughSubject<Void, Never>()

    private var engineStateCancellable: AnyCancellable?
    private var winWaveTask: Task<Void, Never>?

    init(puzzleDate: Date = PuzzleDay.today, countsTowardStats: Bool? = nil,
         currentDay: @escaping () -> Date = { PuzzleDay.today }) {
        let engine = GameEngine(puzzleDate: puzzleDate)
        self.engine = engine
        super.init(storageKeyPrefix: "diagone", gameType: .diagone, puzzleDate: puzzleDate,
                   countsTowardStats: countsTowardStats, currentDay: currentDay)
        engineStateCancellable = engine.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }

        if started, let data = loadSavedState() {
            _ = restoreGameState(from: data)
        }
    }

    // MARK: - Template Method Overrides

    override func onStartGame() {
        showMainInput = false
        engine.reset()
        mainInput = Array(repeating: "", count: 6)
#if DEBUG
        seedUITestPlacementIfNeeded()
#endif
    }

    override func onClearGame() {
        winWaveTask?.cancel()
        showMainInput = false
        mainInput = Array(repeating: "", count: 6)
        fadingPanePieceIds = []
        endDragging()
        engine.reset()
    }

    override func onPause() {
        endDragging()
    }

    override func checkGameSolved() -> Bool {
        let allPlaced = engine.state.targets.allSatisfy { $0.pieceId != nil }
        let mainFilled = engine.state.mainDiagonal.value.allSatisfy { !$0.isEmpty }
        guard allPlaced && mainFilled else { return false }
        return engine.state.solved
    }

    override func encodeGameState() -> Data? {
        try? JSONEncoder().encode(engine.state)
    }

    override func restoreGameState(from data: Data) -> Bool {
        guard let state = try? JSONDecoder().decode(GameState.self, from: data),
              engine.restore(state) else { return false }
        fadingPanePieceIds = Set(state.targets.compactMap(\.pieceId))
        showMainInput = !finished && state.targets.allSatisfy { $0.pieceId != nil }
        mainInput = state.mainDiagonal.value
        return true
    }

    // MARK: - Diagone-Specific Win Sequence

    /// 11 wave steps × 70ms + 200ms tail = 900ms to last bounce peak.
    override var hapticDelay: TimeInterval { 0.07 * 10 + 0.2 }

    override func runWinSequence() {
        winWaveTask?.cancel()
        if UIAccessibility.isReduceMotionEnabled {
            Haptics.notify(.success)
            return
        }

        winWaveTask = Task(priority: .userInitiated) { @MainActor in
            self.winWaveTrigger &+= 1

            let clock = ContinuousClock()
            try? await clock.sleep(for: .milliseconds(Int(self.hapticDelay * 1000)))
            guard !Task.isCancelled else { return }
            Haptics.notify(.success)
        }
    }

    override func onIncorrectAttempt() {
        clearMainDiagonal(hideInput: false)
    }

    private func maybeHandleCompletionState() {
        guard engine.state.targets.allSatisfy({ $0.pieceId != nil }),
              engine.state.mainDiagonal.value.allSatisfy({ !$0.isEmpty }) else { return }
        submitAnswer()
        if finished { showMainInput = false }
    }

    deinit {
        winWaveTask?.cancel()
    }

    // MARK: - Main Diagonal

    private func clearMainDiagonal(hideInput: Bool = true, persist: Bool = true) {
        let count = engine.state.mainDiagonal.cells.count
        let empty = Array(repeating: "", count: count)
        mainInput = empty
        if hideInput {
            showMainInput = false
        }
        engine.setMainDiagonal(empty)
        if persist {
            saveState()
        }
    }

    func commitMainInput() {
        guard !finished else { return }
        var letters: [String] = []
        for ch in mainInput {
            if let first = ch.uppercased().first {
                letters.append(String(first))
            } else {
                letters.append("")
            }
        }
        engine.setMainDiagonal(letters)
        maybeHandleCompletionState()
        if !finished { saveState() }
    }

    // MARK: - Piece Placement

    var isSolved: Bool {
        engine.state.solved
    }

    func validTargets(for pieceId: String) -> [String] {
        engine.validTargets(for: pieceId)
    }

    @discardableResult
    func handleDrop(pieceId: String, onto targetId: String) -> Bool {
        guard !finished else { return false }
        let original = engine.state.pieces.first(where: { $0.id == pieceId })?.placedOn
        if original == targetId { return true }
        let (success, replacedId) = engine.placeOrReplace(pieceId: pieceId, on: targetId)
        if success {
            if original != nil { clearMainDiagonal(persist: false) }
            fadingPanePieceIds.insert(pieceId)
            if let rid = replacedId { fadingPanePieceIds.remove(rid) }
            if engine.state.targets.allSatisfy({ $0.pieceId != nil }) {
                withAnimation { showMainInput = true }
            }
            saveState()
            maybeHandleCompletionState()
        } else {
            Haptics.notify(.error)
        }
        return success
    }

    @discardableResult
    func removePiece(from targetId: String) -> Bool {
        guard !finished else { return false }
        guard let removedId = engine.removePiece(from: targetId) else { return false }
        fadingPanePieceIds.remove(removedId)
        withAnimation(.easeInOut(duration: 0.1)) {
            clearMainDiagonal(persist: false)
        }
        // Coalesce encoding and UserDefaults I/O after the visual state change.
        // pause() still flushes immediately, so this cannot lose progress when
        // the player leaves the game before the debounce fires.
        debouncedSave()
        return true
    }

    // MARK: - Drag Hooks

    func dragEntered(targetId: String) {
        dragHoverTargetId = targetId
    }

    func dragExited(targetId: String) {
        if dragHoverTargetId == targetId {
            dragHoverTargetId = nil
        }
    }

    @MainActor
    func beginDragging(pieceId: String) {
        guard !finished else { return }
        endDragging()
        draggingPieceId = pieceId
    }

    func endDragging() {
        draggingPieceId = nil
        dragHoverTargetId = nil
        dragSourceTargetId = nil
        dragGlobalLocation = nil
        boardDragAnchorFraction = CGPoint(x: 0.5, y: 0.5)
    }

    @MainActor
    func updateDrag(globalLocation: CGPoint) {
        dragGlobalLocation = globalLocation
        dragPositionDidChange.send()
        guard !finished, let pid = draggingPieceId, boardFrameGlobal != .zero else {
            if dragHoverTargetId != nil { dragHoverTargetId = nil }
            return
        }
        let p = CGPoint(x: globalLocation.x - boardFrameGlobal.minX,
                        y: globalLocation.y - boardFrameGlobal.minY)
        let side = min(boardFrameGlobal.size.width, boardFrameGlobal.size.height)
        let gap = BoardView.gridGap(for: side)
        let cell = (side - gap * 5.0) / 6.0
        let pitch = cell + gap
        let valid = Set(engine.validTargets(for: pid))

        func distanceToDiagonal(_ t: GameTarget, point: CGPoint) -> (distance: CGFloat, length: Int) {
            guard let first = t.cells.first, let last = t.cells.last else { return (.greatestFiniteMagnitude, t.length) }
            let a = CGPoint(x: CGFloat(first.col) * pitch + cell / 2.0,
                            y: CGFloat(first.row) * pitch + cell / 2.0)
            let b = CGPoint(x: CGFloat(last.col) * pitch + cell / 2.0,
                            y: CGFloat(last.row) * pitch + cell / 2.0)
            let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let ap = CGPoint(x: point.x - a.x, y: point.y - a.y)
            let abLen2 = max(ab.x*ab.x + ab.y*ab.y, 0.0001)
            var tParam = (ap.x*ab.x + ap.y*ab.y) / abLen2
            tParam = min(max(tParam, 0.0), 1.0)
            let proj = CGPoint(x: a.x + ab.x * tParam, y: a.y + ab.y * tParam)
            let dx = point.x - proj.x
            let dy = point.y - proj.y
            return (sqrt(dx*dx + dy*dy), t.length)
        }

        var bestId: String? = nil
        var bestDist: CGFloat = .greatestFiniteMagnitude

        for t in engine.state.targets where valid.contains(t.id) {
            let (dist, len) = distanceToDiagonal(t, point: p)
            let radius = cell * (0.48 - 0.018 * CGFloat(len - 1))
            let rows = t.cells.map(\.row)
            let cols = t.cells.map(\.col)
            if let minR = rows.min(), let maxR = rows.max(), let minC = cols.min(), let maxC = cols.max() {
                let box = CGRect(x: CGFloat(minC) * pitch - cell * 0.25,
                                 y: CGFloat(minR) * pitch - cell * 0.25,
                                 width: CGFloat(maxC - minC) * pitch + cell * 1.5,
                                 height: CGFloat(maxR - minR) * pitch + cell * 1.5)
                guard box.contains(p) else { continue }
            }
            guard dist <= radius else { continue }
            if dist < bestDist { bestDist = dist; bestId = t.id }
        }

        if dragHoverTargetId != bestId {
            dragHoverTargetId = bestId
        }
    }

    @MainActor
    func finishDrag() {
        defer { endDragging() }
        guard !finished, let pieceID = draggingPieceId else { return }
        if let targetID = dragHoverTargetId {
            handleDrop(pieceId: pieceID, onto: targetID)
        } else if let source = dragSourceTargetId, isDropInChipTray(dragGlobalLocation) {
            handleTap(on: source)
        }
    }

    @MainActor
    func beginDraggingFromBoard(targetId: String, fingerGlobal: CGPoint) {
        guard !finished else { return }
        guard let target = engine.state.targets.first(where: { $0.id == targetId }),
              let pieceId = target.pieceId else { return }

        dragSourceTargetId = targetId
        draggingPieceId = pieceId
        dragHoverTargetId = nil

        if let startCell = target.cells.first, boardFrameGlobal != .zero {
            let side = min(boardFrameGlobal.width, boardFrameGlobal.height)
            let gap = BoardView.gridGap(for: side)
            let boardCellSize = (side - gap * 5.0) / 6.0
            let pitch = boardCellSize + gap
            let pieceSize = CGFloat(target.length) * boardCellSize + CGFloat(max(target.length - 1, 0)) * gap
            let pieceMinX = boardFrameGlobal.minX + CGFloat(startCell.col) * pitch
            let pieceMinY = boardFrameGlobal.minY + CGFloat(startCell.row) * pitch
            boardDragAnchorFraction = CGPoint(
                x: (fingerGlobal.x - pieceMinX) / pieceSize,
                y: (fingerGlobal.y - pieceMinY) / pieceSize
            )
        }

        // The board only hides the source visually. Commit the move on
        // drop so cancellation, pause and background saves are lossless.
    }

    private func isDropInChipTray(_ point: CGPoint?) -> Bool {
        guard let point, chipTrayFrameGlobal != .zero else { return false }
        return chipTrayFrameGlobal.insetBy(dx: -24, dy: -24).contains(point)
    }

    func isPaneChipInactive(_ pieceId: String) -> Bool {
        let placed = engine.state.pieces.first(where: { $0.id == pieceId })?.placedOn != nil
        return placed || fadingPanePieceIds.contains(pieceId)
    }

    func spokenRow(_ index: Int) -> String {
        let letters = engine.state.board[index].enumerated().map { column, value in
            if !value.isEmpty { return value }
            return column == index ? "diagonal blank" : "blank"
        }
        return "Row \(index + 1), " + letters.joined(separator: ", ")
    }

    // MARK: - Taps

    func handleTap(on targetId: String) {
        guard !finished else { return }
        guard removePiece(from: targetId) else { return }
        Haptics.impactAfterUIUpdate(.soft)
    }

    func handleTap(at cell: Cell) {
        guard !finished else { return }
        guard let targetId = engine.occupiedTargetId(containing: cell) else { return }
        handleTap(on: targetId)
    }

#if DEBUG
    private func seedUITestPlacementIfNeeded() {
        guard SecurityPolicy.shouldSeedDiagoneUITestPiece else { return }
        _ = handleDrop(pieceId: "p1", onto: "d_len1_a")
    }
#endif

    // MARK: - Keyboard Input

    func typeKey(_ key: String) {
        guard !finished else { return }
        let up = key.uppercased()
        if let idx = mainInput.firstIndex(where: { $0.isEmpty }) {
            mainInput[idx] = up
        }
        commitMainInput()
    }

    func deleteKey() {
        guard !finished else { return }
        if let idx = (0..<mainInput.count).reversed().first(where: { !mainInput[$0].isEmpty }) {
            mainInput[idx] = ""
            commitMainInput()
        }
    }
}
