import Foundation

enum TaskDates {
    static func day(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// "yyyy-MM-dd" as the start of that day; nil when there is no such day.
    static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              day(date, calendar: calendar) == key else { return nil }
        return date
    }
    /// Days from today to `key`, negative when it has passed (a day is a day, also when the clocks change).
    static func days(from today: Date, to key: String, calendar: Calendar) -> Int? {
        date(key, calendar: calendar).flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: $0).day }
    }
    /// «viernes», or «4 de noviembre».
    static func name(_ key: String, calendar: Calendar, weekday: Bool) -> String {
        guard let date = date(key, calendar: calendar) else { return key }
        if weekday { return ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"][calendar.component(.weekday, from: date) - 1] }
        let months = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
        return "\(calendar.component(.day, from: date)) de \(months[calendar.component(.month, from: date) - 1])"
    }

    static func minute(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }

    /// A due moment strictly before `now`; a day without time expires once the day is over.
    static func passed(_ due: TaskDue, now: Date, calendar: Calendar) -> Bool {
        let today = day(now, calendar: calendar)
        if due.date != today { return due.date < today }
        guard let time = due.time else { return false }
        return time < minute(now, calendar: calendar)
    }

    /// Later due day (or same day, later time). Clearing or setting a first date is not a postponement.
    static func isLater(_ new: TaskDue?, than old: TaskDue?) -> Bool {
        guard let new, let old else { return false }
        if new.date != old.date { return new.date > old.date }
        guard let newTime = new.time, let oldTime = old.time else { return false }
        return newTime > oldTime
    }
}
