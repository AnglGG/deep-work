import Foundation
import CalendarDomain

func dateParsingChecks(_ checks: Checks) throws {
    let stamps = ["2026-10-25T01:30:00Z", "2026-10-25T01:30:00.123Z",
        "2026-10-25T01:30:00.123456789Z", "2026-10-25T01:30:00.1+02:00",
        "2026-10-25T01:30:00+0200", "2026-03-29T01:59:59.999Z",
        "2026-03-29T02:00:00Z", "", "invalid", "2026-99-99T00:00:00Z"]
    func original(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]; return iso.date(from: text)
    }
    let expected = stamps.map(original)
    for (index, stamp) in stamps.enumerated() {
        try checks.check("Calendar ISO parser preserves original result \(index)", CalendarDates.parse(stamp) == expected[index])
    }
    // More distinct inputs than the cache holds: eviction cannot change values.
    let distinct = (0..<600).map { CalendarDates.text(Date(timeIntervalSince1970: Double($0) * 3600)) }
    let dates = distinct.map(original)
    let lock = NSLock()
    var matches = true
    DispatchQueue.concurrentPerform(iterations: 1200) { index in
        let position = index % distinct.count
        let valid = CalendarDates.parse(distinct[position]) == dates[position]
            && CalendarDates.parse(stamps[index % stamps.count]) == expected[index % stamps.count]
        if !valid { lock.lock(); matches = false; lock.unlock() }
    }
    try checks.check("Calendar ISO parser survives concurrent mixed formats and eviction", matches)
    let first = "2026-10-25T01:30:00.000Z", changed = "2026-10-25T02:30:00.000Z"
    try checks.check("Changed external timestamp is a distinct value", CalendarDates.parse(changed)!.timeIntervalSince(CalendarDates.parse(first)!) == 3600)
}
