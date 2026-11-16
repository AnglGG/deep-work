import Foundation

enum OriginTime {
    /// An origin timestamp («2026-11-10T15:22:41.612000Z», «…+01:00»): fractions of any length are dropped.
    static func instant(_ text: String) -> Date? {
        if let date = fast(text) { return date }
        var value = text
        if let dot = value.firstIndex(of: ".") {
            let rest = value[value.index(after: dot)...].drop { $0.isNumber }
            value = String(value[..<dot]) + rest
        }
        return format.date(from: value)
    }
    /// One formatter for every call that the fast path cannot read; ISO8601DateFormatter is thread-safe.
    nonisolated(unsafe) private static let format = ISO8601DateFormatter()

    /// «YYYY-MM-DDTHH:MM:SS[.fraction](Z|±HH:MM)» read by hand: the per-minute T3 read parses hundreds of these, and
    /// ICU parsing was its largest CPU cost at rest. Anything else returns nil and goes to the formatter.
    static func fast(_ text: String) -> Date? {
        let b = Array(text.utf8)
        func number(_ start: Int, _ count: Int) -> Int? {
            guard start + count <= b.count else { return nil }
            var value = 0
            for byte in b[start..<start + count] {
                guard byte >= 48, byte <= 57 else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        guard b.count >= 20, b[4] == 45, b[7] == 45, b[10] == 84, b[13] == 58, b[16] == 58,
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 60 else { return nil }
        var index = 19
        if b[index] == 46 {
            index += 1
            while index < b.count, b[index] >= 48, b[index] <= 57 { index += 1 }
        }
        guard index < b.count else { return nil }
        var offset = 0
        if b[index] == 90 {
            guard index + 1 == b.count else { return nil }
        } else if b[index] == 43 || b[index] == 45 {
            guard index + 6 == b.count, b[index + 3] == 58, let hours = number(index + 1, 2), let minutes = number(index + 4, 2),
                  hours < 24, minutes < 60 else { return nil }
            offset = (hours * 60 + minutes) * 60 * (b[index] == 43 ? 1 : -1)
        } else { return nil }
        // Days since 1970-01-01 for a proleptic Gregorian date (Howard Hinnant's days_from_civil).
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146_097 + doe - 719_468
        guard day <= Self.daysIn(month, year) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(days * 86_400 + hour * 3_600 + minute * 60 + second - offset))
    }
    private static func daysIn(_ month: Int, _ year: Int) -> Int {
        switch month {
        case 2: return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
}
