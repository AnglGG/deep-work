import Foundation

/// How often a routine repeats. Weekdays are ISO numbers: 1 is Monday, 7 is Sunday.
public enum RoutineRecurrence: Hashable {
    case daily
    case weekdays(Set<Int>)
    /// Every N days counted from the routine's first day.
    case everyDays(Int)
}

/// What ⌘K hands over to create a routine.
public struct RoutineDraft: Hashable {
    public var title: String
    public var recurrence: RoutineRecurrence
    /// Local start time in minutes after midnight.
    public var startMinutes: Int
    public var durationMinutes: Int
    /// First local day ("yyyy-MM-dd"); nothing is drawn before it and every-N-days counts from it.
    public var firstDay: String
    public init(title: String, recurrence: RoutineRecurrence, startMinutes: Int, durationMinutes: Int, firstDay: String) {
        self.title = title; self.recurrence = recurrence; self.startMinutes = startMinutes
        self.durationMinutes = durationMinutes; self.firstDay = firstDay
    }
}

/// Local day keys ("yyyy-MM-dd") in a given calendar, without locale-dependent formatters.
public enum RoutineDays {
    public static func key(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Start of that local day, or nil for a malformed or impossible key.
    public static func date(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              Self.key(date, calendar) == key else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// ISO weekday: 1 is Monday, 7 is Sunday.
    public static func isoWeekday(_ date: Date, _ calendar: Calendar) -> Int {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 ? 7 : weekday - 1
    }
}
