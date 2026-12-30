import Foundation

extension Notification.Name {
    static let puzzleDayDidChange = Notification.Name("PuzzleDayDidChange")
}

enum PuzzleDay {
    static let timeZone = TimeZone(secondsFromGMT: 0)!
    static let firstDay = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
    private static let storageFormatter = formatter("yyyy-MM-dd")
    private static let puzzleFormatter = formatter("MM/dd/yyyy")

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = timeZone
        calendar.firstWeekday = 1
        return calendar
    }

    static var today: Date {
        #if DEBUG
        if let day = SecurityPolicy.uiTestDay { return day }
        #endif
        return startOfDay(for: Date())
    }

    static func startOfDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func isToday(_ date: Date) -> Bool {
        startOfDay(for: date) == today
    }

    static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: startOfDay(for: date)) ?? startOfDay(for: date)
    }

    static func storageKey(for date: Date) -> String {
        storageFormatter.string(from: date)
    }

    static func puzzleKey(for date: Date) -> String {
        puzzleFormatter.string(from: date)
    }

    static func displayDate(_ date: Date, style: DateFormatter.Style = .medium) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale.current
        formatter.timeZone = timeZone
        formatter.dateStyle = style
        formatter.timeStyle = .none
        return formatter.string(from: startOfDay(for: date))
    }

    static func puzzleNumber(for date: Date) -> String {
        let raw = formatter("yyyyMMdd").string(from: startOfDay(for: date))
        let value = Int(raw) ?? 0
        return String(format: "#%04d", value % 5000)
    }

    static func date(fromStorageKey key: String) -> Date? {
        guard key.utf8.count == 10, let date = storageFormatter.date(from: key),
              storageKey(for: date) == key else { return nil }
        return date
    }

    static func date(fromPuzzleKey key: String) -> Date? {
        guard key.utf8.count == 10, let date = puzzleFormatter.date(from: key),
              puzzleKey(for: date) == key else { return nil }
        return date
    }

    static func leaderboardContext(for date: Date) -> Int {
        Int(storageKey(for: date).replacingOccurrences(of: "-", with: "")) ?? 0
    }

    static func storagePrefix(for game: GameType) -> String {
        switch game {
        case .diagone: return "diagone"
        case .rhymeAGrams: return "rhymeagrams"
        case .tumblePuns: return "tumblepuns"
        }
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
