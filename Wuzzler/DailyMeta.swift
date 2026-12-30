import Foundation

/// A single reader keeps Play, Archive, statistics and the actual board in
/// agreement. Saves for a different puzzle on the same date stay on disk.
struct DailyMeta: Codable {
    var started: Bool
    var finished: Bool
    var elapsedTime: TimeInterval
    var finishTime: TimeInterval
    var lastUpdated: Date
    var isPractice: Bool?
    var puzzleID: String?
    var playerAtStart: String?

    var countedTime: TimeInterval? {
        isPractice != true && finished && finishTime > 0 ? finishTime : nil
    }

    static func load(key: String) -> DailyMeta? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let meta = try? JSONDecoder().decode(Self.self, from: data),
              (0...31_536_000).contains(meta.elapsedTime),
              (0...31_536_000).contains(meta.finishTime),
              let date = PuzzleDay.date(fromStorageKey: String(key.suffix(10))),
              let prefix = key.split(separator: "_").first,
              let game = GameType.allCases.first(where: { PuzzleDay.storagePrefix(for: $0) == prefix })
        else { return nil }

        let schedule = PuzzleContentService.shared.manifest()
        if let saved = meta.puzzleID, let current = schedule?.identity(for: game, on: date) {
            guard saved == current else { return nil }
        } else if meta.puzzleID == nil, meta.finished, game == .rhymeAGrams,
                  let entry = schedule?.rhymeagrams[PuzzleDay.puzzleKey(for: date)] {
            // Only RhymeAGram had dates overlapping the previous schedule.
            // Match legacy completions to the actual answers before showing a win.
            let stateKey = key.replacingOccurrences(of: "_meta_", with: "_state_")
            if let data = UserDefaults.standard.data(forKey: stateKey) {
                let puzzle = RhymeAGramsPuzzle(letters: entry.letters, solutions: entry.solutions)
                guard let state = try? JSONDecoder().decode(RhymeAGramsState.self, from: data),
                      state.answers.count == 4,
                      RhymeAGramsEngine(puzzle: puzzle, state: state).isSolved else { return nil }
            }
        }
        return meta
    }
}

extension PuzzleContentManifest {
    /// Only include fields that determine legal moves and accepted answers.
    func identity(for game: GameType, on date: Date) -> String? {
        let key = PuzzleDay.puzzleKey(for: date)
        switch game {
        case .diagone:
            return diagone[key]?.joined().uppercased()
        case .rhymeAGrams:
            guard let puzzle = rhymeagrams[key] else { return nil }
            return (puzzle.letters + puzzle.solutions).joined().uppercased()
        case .tumblePuns:
            guard let puzzle = tumblepuns[key] else { return nil }
            let rows = puzzle.words.map { word in
                word.solution + ":" + word.shadedIndices.map(String.init).joined(separator: ",")
            }
            return (rows + [puzzle.answer]).joined(separator: "|").uppercased() + "|" + puzzle.definition
        }
    }
}
