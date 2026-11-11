import Foundation

enum OriginTime {
    /// An origin timestamp («2026-11-10T15:22:41.612000Z», «…+01:00»): fractions of any length are dropped.
    static func instant(_ text: String) -> Date? {
        var value = text
        if let dot = value.firstIndex(of: ".") {
            let rest = value[value.index(after: dot)...].drop { $0.isNumber }
            value = String(value[..<dot]) + rest
        }
        return ISO8601DateFormatter().date(from: value)
    }
}
