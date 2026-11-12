import Foundation

public enum CalendarDates {
    public static func parse(_ text: String) -> Date? {
        CalendarDateParser.parse(text)
    }
    public static func same(_ left:String,_ right:String) -> Bool {
        guard let a=parse(left),let b=parse(right) else{return false}
        return abs(a.timeIntervalSince(b))<1
    }
    public static func text(_ date: Date) -> String {
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.string(from: date)
    }
    public static func range(_ date: Date, week: Bool = false, calendar: Calendar = .current) -> CalendarRange {
        var start = calendar.startOfDay(for: date)
        if week { start = calendar.date(byAdding: .day, value: -(calendar.component(.weekday, from: start) + 5) % 7, to: start)! }
        return CalendarRange(start: start, end: calendar.date(byAdding: .day, value: week ? 7 : 1, to: start)!)
    }
    public static func selection(day: Date, anchor: Double, point: Double? = nil) -> CalendarRange? {
        guard anchor.isFinite, point?.isFinite != false else { return nil }
        let a = min(1435, max(0, (anchor / 5).rounded() * 5))
        let b = min(1440, max(0, ((point ?? (a + 30)) / 5).rounded() * 5))
        let cal = Calendar.current, day = cal.startOfDay(for: day)
        func local(_ minutes: Int) -> Date {
            if minutes == 1440 { return cal.date(byAdding: .day, value: 1, to: day)! }
            return cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)!
        }
        return CalendarRange(start: local(Int(min(a,b))), end: local(Int(max(min(a,b)+5,a,b))))
    }
    static func valid(_ event: CalendarEvent) -> Bool {
        guard let start = parse(event.start), let end = parse(event.end) else { return false }
        return !event.eventID.isEmpty && !event.calendarID.isEmpty && !event.allDay && !event.cancelled && !event.declined && end > start
    }
}

private enum CalendarDateParser {
    static let lock = NSLock()
    /// Every stamp already parsed, canonical ones included: a render reads the same event dates many times, and
    /// parsing one costs far more than finding it here. Bounded: it starts again once it holds `limit` stamps.
    nonisolated(unsafe) static var parsed: [String: Date] = [:]
    static let limit = 4096
    static let fractional: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return value
    }()
    static let whole: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime]
        return value
    }()
    static let seconds = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
    static let milliseconds = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// Canonical UTC stamps written by the app. Keep the formatter's millisecond precision and Double rounding.
    static func canonical(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        guard bytes.count == 20 || bytes.count == 24, bytes.last == 90,
              bytes[4] == 45, bytes[7] == 45, bytes[10] == 84, bytes[13] == 58, bytes[16] == 58, bytes[17] < 54,
              bytes.enumerated().allSatisfy({ index, byte in
                  [4, 7, 10, 13, 16, bytes.count - 1].contains(index) || (bytes.count == 24 && index == 19)
                      || (48...57).contains(byte)
              }), bytes.count == 20 || bytes[19] == 46 else { return nil }
        guard let date = try? (bytes.count == 20 ? seconds : milliseconds).parse(text) else { return nil }
        return Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }
    static func parse(_ text: String) -> Date? {
        // Keep formatter setup out of repeated layout/preparation reads, without sharing mutable options.
        lock.lock(); defer { lock.unlock() }
        if let date = parsed[text] { return date }
        guard let date = canonical(text) ?? fractional.date(from: text) ?? whole.date(from: text) else { return nil }
        if parsed.count >= limit { parsed.removeAll(keepingCapacity: true) }
        parsed[text] = date
        return date
    }
}
