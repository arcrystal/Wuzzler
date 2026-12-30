import XCTest
@testable import Wuzzler

final class PuzzleSolutionTests: XCTestCase {
    func testEveryBundledSolution() throws {
        let emptyCache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manifest = try XCTUnwrap(PuzzleContentService(cacheURL: emptyCache).manifest())
        XCTAssertFalse(manifest.diagone.isEmpty || manifest.rhymeagrams.isEmpty || manifest.tumblepuns.isEmpty)
        for (day, words) in manifest.diagone {
            let game = try placedBoard(day)
            game.setMainDiagonal(diagonal(words))
            XCTAssertTrue(game.state.solved, day)
        }
        for (day, entry) in manifest.rhymeagrams {
            let date = try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: day))
            let game = RhymeAGramsEngine(puzzle: RhymeAGramsPuzzleLibrary.loadPuzzle(for: date))
            for (index, word) in entry.solutions.enumerated() {
                game.selectSlot(index)
                for letter in word { game.appendLetter(String(letter)) }
            }
            XCTAssertTrue(game.isSolved, day)
        }
        for (day, entry) in manifest.tumblepuns {
            let date = try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: day))
            let game = TumblePunsEngine(puzzle: TumblePunsPuzzleLibrary.loadPuzzle(for: date))
            for (index, word) in entry.words.enumerated() {
                game.selectWord(index)
                for letter in word.solution { game.appendLetter(String(letter)) }
            }
            game.selectFinalAnswer()
            for letter in entry.answer where letter.isLetter { game.appendLetter(String(letter)) }
            XCTAssertTrue(game.isSolved, day)
        }
    }

    func testAlternateRhymesNeedFourDistinctWordsAndExactInventory() throws {
        let date = try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: "04/24/2027"))
        let game = RhymeAGramsEngine(puzzle: RhymeAGramsPuzzleLibrary.loadPuzzle(for: date))
        for (index, word) in ["HEAP", "WEEP", "REAP", "BEEP"].enumerated() {
            game.updateAnswer(at: index, to: word)
        }
        XCTAssertTrue(game.isSolved)
        XCTAssertEqual(game.correctAnswerIndices.count, 4)
        for wrong in ["WEAP", "HEAP", "KEEP"] {
            game.updateAnswer(at: 1, to: wrong)
            XCTAssertFalse(game.isSolved)
            XCTAssertLessThan(game.correctAnswerIndices.count, 4)
        }

        // An entirely different rhyme is valid when it uses the same tiles.
        let otherDate = try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: "03/06/2027"))
        let other = RhymeAGramsEngine(puzzle: RhymeAGramsPuzzleLibrary.loadPuzzle(for: otherDate))
        for (index, word) in ["BOOS", "DEWS", "HEWS", "OOZE"].enumerated() {
            other.updateAnswer(at: index, to: word)
        }
        XCTAssertTrue(other.isSolved)
        other.updateAnswer(at: 2, to: "HOSE")
        XCTAssertFalse(other.isSolved)
    }

    func testTumblePunAlternativesPreserveShadedLettersAndFinalClue() throws {
        let date = try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: "03/21/2027"))
        let game = TumblePunsEngine(puzzle: TumblePunsPuzzleLibrary.loadPuzzle(for: date))
        let first = game.puzzle.words[0]
        XCTAssertFalse(first.accepts("SETON")) // S is valid on March 20, but E and O replace T and N here.
        XCTAssertFalse(first.accepts("MELON"))
        XCTAssertFalse(first.accepts("OTENS"))
        for (index, answer) in ["STENO", "MELON", "PINCH", "SNAIL"].enumerated() {
            game.selectWord(index)
            for letter in answer { game.appendLetter(String(letter)) }
        }
        XCTAssertEqual(game.correctWordIndices, [0, 1, 2, 3])
        XCTAssertEqual(game.shadedLetters, "TNEISN")
        game.selectFinalAnswer()
        for letter in "TENNIS" { game.appendLetter(String(letter)) }
        XCTAssertTrue(game.isSolved)
    }

    func testAlternateTumblePunSpellingsAreClueSpecific() throws {
        for (key, spelling) in [("01/18/2027", "ADNAUSEAM"), ("01/30/2027", "AMPHITHEATRE")] {
            let date = try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: key))
            let puzzle = TumblePunsPuzzleLibrary.loadPuzzle(for: date)
            let game = TumblePunsEngine(puzzle: puzzle)
            for (index, word) in puzzle.words.enumerated() {
                game.selectWord(index)
                for letter in word.solution { game.appendLetter(String(letter)) }
            }
            game.selectFinalAnswer()
            for letter in spelling { game.appendLetter(String(letter)) }
            XCTAssertTrue(game.isSolved, key)
            let differentClue = TumblePunsPuzzle(words: puzzle.words, definition: "A different clue",
                                                 answerPattern: puzzle.answerPattern, answer: puzzle.answer)
            XCTAssertFalse(TumblePunsEngine(puzzle: differentClue, state: game.state).isSolved)
            game.deleteLetter()
            game.appendLetter("X")
            XCTAssertFalse(game.isSolved)
        }
    }

    func testAlternativeDiagoneLetters() throws {
        for (day, row, alternative) in [
            ("01/01/2027", 2, "CAGING"), ("01/04/2027", 0, "WEALTH"),
            ("01/14/2027", 0, "DAWNED"), ("01/19/2027", 0, "WATERY"),
            ("01/30/2027", 4, "CATNAP"), ("02/02/2027", 2, "POPESS"),
            ("02/03/2027", 0, "EATERY"), ("02/05/2027", 0, "ZESTER"),
            ("02/14/2027", 2, "QUAVER"), ("02/18/2027", 0, "DEEPER")
        ] {
            let game = try placedBoard(day)
            var letters = diagonal(game.puzzleRowWords)
            letters[row] = "X"
            game.setMainDiagonal(letters)
            XCTAssertFalse(game.state.solved)
            letters[row] = String(Array(alternative)[row])
            game.setMainDiagonal(letters)
            XCTAssertEqual(game.state.board[row].joined(), alternative)
            XCTAssertTrue(game.state.solved, day)
        }
        XCTAssertFalse(GameEngine.acceptsRow("WEALTH", expected: "HEALTH", row: 1))
    }

    private func placedBoard(_ day: String) throws -> GameEngine {
        let game = GameEngine(puzzleDate: try XCTUnwrap(PuzzleDay.date(fromPuzzleKey: day)))
        for (piece, target) in zip(game.state.pieces, game.state.targets) {
            XCTAssertTrue(game.placeOrReplace(pieceId: piece.id, on: target.id).0, day)
        }
        return game
    }

    private func diagonal(_ words: [String]) -> [String] {
        words.enumerated().map { String(Array($0.element)[$0.offset]) }
    }
}
