import SwiftUI

/// The same moves as the drag gesture, using standard, focusable controls.
/// Use the tray's randomized ordering so placement order never reveals a solution.
struct ChipPositionsView: View {
    @ObservedObject var viewModel: GameViewModel
    let topRow: [Bool]
    let focusPiece: String?
    @Environment(\.dismiss) private var dismiss

    private var orderedPieces: [GamePiece] {
        (1...5).flatMap { length -> [GamePiece] in
            let pair = viewModel.engine.state.pieces.filter { $0.length == length }
            return topRow[length - 1] ? pair : Array(pair.reversed())
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Choose a diagonal above or below the center line. Placing a chip on another returns that chip to the tray.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ForEach(orderedPieces) { piece in
                            positionControls(piece)
                                .id(piece.id)
                        }
                        Text("Board rows")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(0..<6, id: \.self) { index in
                            let row = viewModel.engine.state.board[index]
                            Text(row.map { $0.isEmpty ? "·" : $0 }.joined(separator: " "))
                                .font(.system(.title3, design: .monospaced, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .accessibilityLabel(viewModel.spokenRow(index))
                                .accessibilityIdentifier("diagone-row-\(index + 1)")
                        }
                    }
                    .padding()
                }
                .onAppear {
                    if let focusPiece { proxy.scrollTo(focusPiece, anchor: .top) }
                }
            }
            .navigationTitle("Chip positions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func positionControls(_ piece: GamePiece) -> some View {
        let targets = viewModel.engine.state.targets.filter { $0.length == piece.length }
        let letters = piece.letters.map(String.init).joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 6) {
            Text(piece.letters)
                .font(.system(.headline, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("\(piece.length) letters, \(letters)")
            HStack(spacing: 6) {
                position("Tray", piece: piece, target: nil)
                ForEach(targets) { target in
                    position(target.cells.first?.row == 0 ? "Upper" : "Lower", piece: piece, target: target)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func position(_ name: String, piece: GamePiece, target: GameTarget?) -> some View {
        let selected = piece.placedOn == target?.id
        let letters = piece.letters.map(String.init).joined(separator: ", ")
        return Button {
            if let target {
                viewModel.handleDrop(pieceId: piece.id, onto: target.id)
            } else if let original = piece.placedOn {
                viewModel.handleTap(on: original)
            }
        } label: {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .minimumScaleFactor(0.65)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Color.diagoneAccent : Color.boardCell, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.gridLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(letters), \(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("position-\(piece.id)-\(name)")
    }
}
