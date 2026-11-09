import Foundation
import CalendarDomain

func dateParsingChecks(_ checks: Checks) throws {
    let stamps = ["2026-10-25T01:30:00Z", "2026-10-25T01:30:00.123Z",
        "2026-10-25T01:30:00.123456789Z", "2026-10-25T01:30:00.1+02:00",
        "2026-10-25T01:30:00+0200", "2026-03-29T01:59:59.999Z",
        "2026-03-29T02:00:00Z", "2016-12-31T23:59:60Z", "2016-12-31T23:59:60.123Z",
        "1582-10-10T00:00:00Z", "2026-02-30T01:00:00Z", "2026-10-25T24:00:00Z",
        "", "invalid", "2026-99-99T00:00:00Z"]
    func original(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]; return iso.date(from: text)
    }
    // Every stored millisecond, including dates before the epoch, keeps the original exact Date value.
    for second in [-315619200.0, 1792891800.0] {
        let matches = (0..<1000).allSatisfy { millisecond in
            let stamp = CalendarDates.text(Date(timeIntervalSince1970: second + Double(millisecond) / 1000))
            return CalendarDates.parse(stamp) == original(stamp)
        }
        try checks.check("Canonical milliseconds agree exactly with original at \(second)", matches)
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
    // A ledger bigger than the 512-entry cache must not stall navigation when its dates are read again.
    let ledger = (0..<1000).map { CalendarDates.text(Date(timeIntervalSince1970: 1792843200 - Double($0 * 21600))) }
    let start = ProcessInfo.processInfo.systemUptime
    var checksum = 0.0
    for _ in 0..<8 { for stamp in ledger { checksum += CalendarDates.parse(stamp)!.timeIntervalSince1970 } }
    try checks.check("Repeated ledger date reads avoid a quarter-second stall after cache eviction",
        ProcessInfo.processInfo.systemUptime - start < 0.25 && checksum > 0)
    let first = "2026-10-25T01:30:00.000Z", changed = "2026-10-25T02:30:00.000Z"
    try checks.check("Changed external timestamp is a distinct value", CalendarDates.parse(changed)!.timeIntervalSince(CalendarDates.parse(first)!) == 3600)
}
