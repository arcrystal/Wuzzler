import Foundation

/// One rounding rule for completed games, shared results and Game Center.
enum SolveTime {
    static func centiseconds(from time: TimeInterval) -> Int {
        guard time.isFinite, time > 0, time * 100 < Double(Int.max) else { return 0 }
        return max(1, Int((time * 100).rounded()))
    }

    static func formatted(_ time: TimeInterval) -> String {
        let value = centiseconds(from: time)
        return String(format: "%ld:%02ld.%02ld", value / 6000, value / 100 % 60, value % 100)
    }
}
