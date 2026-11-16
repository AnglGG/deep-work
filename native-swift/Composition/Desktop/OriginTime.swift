import Foundation

enum OriginTime {
    /// An origin timestamp («2026-11-10T15:22:41.612000Z», «…+01:00»): fractions of any length are dropped.
    static func instant(_ text: String) -> Date? {
        var value = text
        if let dot = value.firstIndex(of: ".") {
            let rest = value[value.index(after: dot)...].drop { $0.isNumber }
            value = String(value[..<dot]) + rest
        }
        return format.date(from: value)
    }
    /// One formatter for every call: building one per date (ICU setup) was the largest CPU cost of the per-minute T3 read.
    /// ISO8601DateFormatter is thread-safe, and the readers call this off the main thread.
    nonisolated(unsafe) private static let format = ISO8601DateFormatter()
}
