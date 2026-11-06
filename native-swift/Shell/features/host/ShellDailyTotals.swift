import Foundation

// Closed work changes with Sessions' revision; the live contribution changes with the clock.
struct ShellDailyTotals {
    private var revision: UUID?
    private var calendar: Calendar?
    private var day: Date?
    private var activeID: String?
    private var deep = 0.0, total = 0.0
    private var liveDeep = 0, liveTotal = 0

    mutating func totals(_ records: [ShellRecord], revision: UUID?, active: ShellSnapshot,
                         now: Double, calendar: Calendar = .current, visit: () -> Void = {}) -> (Int, Int) {
        let date = Date(timeIntervalSince1970: now / 1000)
        let day = calendar.startOfDay(for: date)
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let plain = Date.ISO8601FormatStyle()
        func isToday(_ record: ShellRecord) -> Bool {
            guard let start = (try? iso.parse(record.startedAt)) ?? (try? plain.parse(record.startedAt)) else { return false }
            return calendar.isDate(start, inSameDayAs: date)
        }
        if revision == nil || self.revision != revision || self.calendar != calendar || self.day != day || activeID != active.active?.id {
            deep = 0; total = 0; liveDeep = 0; liveTotal = 0
            for record in records {
                visit()
                guard isToday(record) else { continue }
                if record.id == active.active?.id {
                    liveTotal += 1
                    if record.kind == "deep" { liveDeep += 1 }
                } else {
                    total += record.elapsedMs
                    if record.kind == "deep" { deep += record.elapsedMs }
                }
            }
            self.revision = revision; self.calendar = calendar; self.day = day; activeID = active.active?.id
        }
        let live = active.active.flatMap { isToday($0) ? $0 : nil }
        let totalMs = total + Double(liveTotal) * active.elapsedMs + (live == nil ? 0 : active.elapsedMs)
        let deepMs = deep + Double(liveDeep) * active.elapsedMs + (live?.kind == "deep" ? active.elapsedMs : 0)
        return (Int(deepMs / 60000), Int(totalMs / 60000))
    }
}
