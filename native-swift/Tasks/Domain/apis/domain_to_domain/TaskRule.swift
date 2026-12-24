import Foundation

/// How often a task comes back, as calendars write it («FREQ=WEEKLY;BYDAY=MO,WE»): the text that goes with a new task, and what each origin asks for.
public struct TaskRule: Equatable, Sendable {
    public enum Every: String, Sendable { case day = "DAILY", week = "WEEKLY", month = "MONTHLY", year = "YEARLY" }
    public var every: Every, interval: Int
    /// Of a week: 1 is Monday. Empty: the day of its date.
    public var days: [Int]
    public init(_ every: Every, interval: Int = 1, days: [Int] = []) { self.every = every; self.interval = max(1, interval); self.days = Array(Set(days)).sorted() }

    private static let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
    public init?(_ text: String) {
        var parts: [String: String] = [:]
        for part in text.split(separator: ";") { let pair = part.split(separator: "=", maxSplits: 1); guard pair.count == 2 else { return nil }; parts[String(pair[0])] = String(pair[1]) }
        guard let every = parts["FREQ"].flatMap(Every.init), let interval = Int(parts["INTERVAL"] ?? "1"), (1...366).contains(interval) else { return nil }
        let days = (parts["BYDAY"] ?? "").split(separator: ",").map { Self.codes.firstIndex(of: String($0)) }
        guard !days.contains(nil), days.isEmpty || every == .week else { return nil }
        self.init(every, interval: interval, days: days.map { $0! + 1 })
    }
    public var text: String {
        "FREQ=" + every.rawValue + (interval == 1 ? "" : ";INTERVAL=\(interval)") + (days.isEmpty ? "" : ";BYDAY=" + days.map { Self.codes[$0 - 1] }.joined(separator: ","))
    }
    /// Todoist reads it in words; in English it does not depend on the account. With its first date apart, it begins there.
    public var todoist: String {
        let names = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"], unit = ["DAILY": "day", "WEEKLY": "week", "MONTHLY": "month", "YEARLY": "year"][every.rawValue]!
        if interval == 1, !days.isEmpty { return "every " + (days == [1, 2, 3, 4, 5] ? "weekday" : days.map { names[$0 - 1] }.joined(separator: ", ")) }
        return interval == 1 ? "every " + unit : "every \(interval) \(unit)s"
    }
    /// «cada lunes y miércoles», «entre semana», «cada 2 semanas».
    public var spanish: String {
        let names = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
        if interval == 1, !days.isEmpty {
            if days == [1, 2, 3, 4, 5] { return "entre semana" }
            if days == [6, 7] { return "cada fin de semana" }
            let said = days.map { names[$0 - 1] }; return "cada " + (said.count == 1 ? said[0] : said.dropLast().joined(separator: ", ") + " y " + said.last!)
        }
        let unit: (String, String) = switch every { case .day: ("día", "días"); case .week: ("semana", "semanas"); case .month: ("mes", "meses"); case .year: ("año", "años") }
        return interval == 1 ? "cada " + unit.0 : "cada \(interval) " + unit.1
    }
    /// Its first date from `today` on.
    public func first(from today: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: today); guard !days.isEmpty else { return start }
        return (0..<7).lazy.compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.first { days.contains((calendar.component(.weekday, from: $0) + 5) % 7 + 1) } ?? start
    }
}
