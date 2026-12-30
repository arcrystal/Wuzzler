import SwiftUI

private struct TileBounceState { var scale: CGFloat = 1.0 }

private struct BoardFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// Renders the 6×6 game board. Displays individual cells with letters, highlights
/// for the main diagonal and drag feedback. Taps and drags resolve their
/// starting cells against the same board frame, including corner targets.
struct BoardView: View {
    @EnvironmentObject private var viewModel: GameViewModel
    @Environment(\.gameAccent) private var gameAccent
    /// Optional row index to highlight during the win animation. When non‑nil
    /// the specified row is tinted with the accent colour.
    var highlightRow: Int?
    @GestureState private var movingChip = false

    var body: some View {
        GeometryReader { geo in
            let side: CGFloat = min(geo.size.width, geo.size.height)
            let gap: CGFloat = Self.gridGap(for: side)
            let cellSize: CGFloat = (side - gap * 5) / 6.0

            GridLayer(cellSize: cellSize, gap: gap, highlightRow: highlightRow)
            .frame(width: side, height: side)
            .background(boardFrameReporter)
            .modifier(Shake(animatableData: CGFloat(viewModel.shakeTrigger)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Diagone board"))
            .accessibilityValue((0..<6).map(viewModel.spokenRow).joined(separator: ". "))
            .accessibilityIdentifier("diagone-board")
            .contentShape(Rectangle())
            .highPriorityGesture(
                SpatialTapGesture()
                    .onEnded { value in
                        guard let cell = Self.cell(at: value.location, cellSize: cellSize, gap: gap) else { return }
                        viewModel.handleTap(at: cell)
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 10, coordinateSpace: .global)
                    .updating($movingChip) { _, moving, _ in moving = true }
                    .onChanged { value in
                        if viewModel.dragSourceTargetId == nil {
                            let frame = viewModel.boardFrameGlobal
                            let start = CGPoint(x: value.startLocation.x - frame.minX, y: value.startLocation.y - frame.minY)
                            guard let cell = Self.cell(at: start, cellSize: cellSize, gap: gap),
                                  let target = viewModel.engine.occupiedTargetId(containing: cell) else { return }
                            viewModel.beginDraggingFromBoard(targetId: target, fingerGlobal: value.startLocation)
                        }
                        viewModel.updateDrag(globalLocation: value.location)
                    }
                    .onEnded { value in
                        guard viewModel.dragSourceTargetId != nil else { return }
                        viewModel.updateDrag(globalLocation: value.location)
                        viewModel.finishDrag()
                    }
            )
            .onChange(of: movingChip) { _, active in
                if !active && viewModel.dragSourceTargetId != nil { viewModel.endDragging() }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: BoardFrameKey.self,
                                           value: proxy.frame(in: .global))
                }
            )
            .onPreferenceChange(BoardFrameKey.self) { rect in
                if viewModel.boardFrameGlobal != rect {
                    viewModel.boardFrameGlobal = rect
                }
            }
            .overlay(alignment: .bottom) {
                if viewModel.showIncorrectFeedback {
                    IncorrectToastView()
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    static func gridGap(for side: CGFloat) -> CGFloat {
        max(2, min(4, side * 0.008))
    }

    static func cell(at location: CGPoint, cellSize: CGFloat, gap: CGFloat) -> Cell? {
        guard location.x >= 0, location.y >= 0 else { return nil }
        let pitch = cellSize + gap
        let col = Int(location.x / pitch)
        let row = Int(location.y / pitch)
        guard (0..<6).contains(row), (0..<6).contains(col) else { return nil }

        let xInCell = location.x - CGFloat(col) * pitch
        let yInCell = location.y - CGFloat(row) * pitch
        guard xInCell <= cellSize, yInCell <= cellSize else { return nil }

        return Cell(row: row, col: col)
    }

    private var boardFrameReporter: some View {
        GeometryReader { p in
            Color.clear
                .onAppear { viewModel.boardFrameGlobal = p.frame(in: .global) }
                .onChange(of: p.size, initial: true) { _, _ in
                    viewModel.boardFrameGlobal = p.frame(in: .global)
                }
        }
    }
}

fileprivate struct GridLayer: View {
    @EnvironmentObject private var viewModel: GameViewModel
    @Environment(\.gameAccent) private var gameAccent
    let cellSize: CGFloat
    let gap: CGFloat
    let highlightRow: Int?
    
    @ViewBuilder
    private func makeCell(isMain: Bool,
                          isHover: Bool,
                          isHighlighted: Bool,
                          letter: String,
                          cellSize: CGFloat,
                          delay: Double) -> some View {
        let cornerRadius = cellSize * 0.12
        let baseRect = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(isMain ? gameAccent : (isHighlighted ? gameAccent.opacity(0.18) : Color.boardCell))
        let stroked = baseRect
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.gridLine, lineWidth: 1))
        let withHover = stroked
            .overlay(
                Group {
                    if isHover {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.hoverHighlight).allowsHitTesting(false)
                    }
                }
            )
        let withText = withHover
            .overlay(
                Group {
                    if !letter.isEmpty {
                        Text(letter)
                            .font(.system(size: cellSize * 0.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.letter)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    }
                }
            )
        let framed = withText
            .frame(width: cellSize, height: cellSize)
            .compositingGroup()

        framed
            .keyframeAnimator(initialValue: TileBounceState(), trigger: viewModel.winWaveTrigger) { content, state in
                content.scaleEffect(state.scale)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.0, duration: delay)
                    SpringKeyframe(1.2, duration: 0.18, spring: .init(response: 0.36, dampingRatio: 0.62))
                    SpringKeyframe(1.0,  duration: 0.32, spring: .init(response: 0.40, dampingRatio: 0.72))
                }
            }
    }


    var body: some View {
        
        let engine = viewModel.engine
        let board  = engine.state.board
        let mainCells = Set(engine.state.mainDiagonal.cells)
        let sourceCells = Set(engine.state.targets.first { $0.id == viewModel.dragSourceTargetId }?.cells ?? [])
        let hoverCells: Set<Cell> = {
            if let tid = viewModel.dragHoverTargetId,
               let t = engine.state.targets.first(where: { $0.id == tid }) {
                return Set(t.cells)
            }
            return []
        }()

        return VStack(spacing: gap) {
            ForEach(0..<6, id: \.self) { r in
                HStack(spacing: gap) {
                    ForEach(0..<6, id: \.self) { c in
                        let id = Cell(row: r, col: c)
                        // Precompute simple values to reduce expression complexity
                        let waveStep = r + c
                        let isMain = mainCells.contains(id)
                        let isHover = hoverCells.contains(id)
                        let isHighlighted = highlightRow == r
                        let letter = sourceCells.contains(id) ? "" : board[r][c]

                        // NEW: baseline + per-step
                        let baseDelay = 0.02    // 20ms so no tile has 0 delay
                        let stepDelay = 0.07
                        let delay = baseDelay + stepDelay * Double(waveStep)

                        makeCell(isMain: isMain,
                                 isHover: isHover,
                                 isHighlighted: isHighlighted,
                                 letter: letter,
                                 cellSize: cellSize,
                                 delay: delay)
                    }
                }
            }
        }
    }
}
