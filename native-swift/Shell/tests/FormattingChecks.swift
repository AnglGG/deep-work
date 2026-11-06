import AppKit
import Sessions
@testable import AppShell

func formattingChecks(_ checks: Checks) throws {
    try checks.expect("Native status timer preserves long total minutes and leading zero", ShellFormatting.clock(7500000) == "125:00" && ShellFormatting.clock(300000) == "05:00")
    try checks.expect("Stopwatch uses elapsed floor and hour notation", ShellFormatting.clock(999, stopwatch: true) == "0:00" && ShellFormatting.clock(3600000, stopwatch: true) == "1:00:00")
    try checks.expect("Mini clock preserves total minutes", ShellFormatting.miniClock(3600000) == "60:00")
    try checks.expect("Worked duration retains legacy h/min labels", ShellFormatting.worked(3600000) == "1 h" && ShellFormatting.worked(3900000) == "1 h 05")
}

func totalsBenchmark(_ checks: Checks) throws {
    let row = "{\"id\":\"record\",\"objective\":\"fixture\",\"kind\":\"deep\",\"mode\":\"timer\",\"targetMs\":60000,\"elapsedMs\":60000,\"startedAt\":\"2026-10-24T12:00:00.000Z\",\"phase\":\"finished\",\"audioPaused\":false}"
    let record = try JSONDecoder().decode(SessionRecord.self, from: Data(row.utf8))
    let records = Array(repeating: record, count: 10000)
    let clock = Clock()
    let sessions = try makeSessions(storage: BenchmarkStorage(records), clock: clock)
    var visits = 0
    let start = Date()
    for _ in 0..<100 {
        _ = ShellFormatting.totals(records, active: sessions.snapshot(), now: Clock().now, visit: { visits += 1 })
    }
    print("TOTALS_BASELINE records=10000 refreshes=100 visits=\(visits) seconds=\(Date().timeIntervalSince(start))")
    try checks.expect("Baseline evaluates every closed record", visits == 1000000)
    var cache = ShellDailyTotals(), optimizedVisits = 0
    let oracle = ShellFormatting.totals(records, active: sessions.snapshot(), now: Clock().now)
    let optimizedStart = Date()
    for _ in 0..<100 {
        let value = cache.totals(records, revision: sessions.recordsRevision, active: sessions.snapshot(), now: Clock().now, visit: { optimizedVisits += 1 })
        try checks.expect("Cached totals preserve original values", value == oracle)
    }
    print("TOTALS_OPTIMIZED records=10000 refreshes=100 visits=\(optimizedVisits) seconds=\(Date().timeIntervalSince(optimizedStart))")
    try checks.expect("Unchanged refreshes scan closed records once", optimizedVisits == 10000)
    let shallow = try JSONDecoder().decode(SessionRecord.self, from: Data(row.replacingOccurrences(of: "deep", with: "shallow").utf8))
    try checks.expect("Edited kind updates deep and total independently", cache.totals([shallow], revision: UUID(), active: sessions.snapshot(), now: clock.now) == (0, 1))
    let revised = UUID()
    let empty = cache.totals([], revision: revised, active: sessions.snapshot(), now: Clock().now)
    try checks.expect("Replacement or deletion invalidates totals", empty == (0, 0))
    let restored = cache.totals(records, revision: UUID(), active: sessions.snapshot(), now: Clock().now)
    try checks.expect("Undo restores totals", restored == oracle)
    let tomorrow = Clock().now + 86400000
    try checks.expect("Day change invalidates totals", cache.totals(records, revision: sessions.recordsRevision, active: sessions.snapshot(), now: tomorrow) == ShellFormatting.totals(records, active: sessions.snapshot(), now: tomorrow))
    var calendar = Calendar.current
    calendar.timeZone = TimeZone(secondsFromGMT: 28800)!
    let zoned = cache.totals(records, revision: sessions.recordsRevision, active: sessions.snapshot(), now: Clock().now, calendar: calendar, visit: { optimizedVisits += 1 })
    try checks.expect("Changed zone respects local start day", zoned == (0, 0))
    try checks.expect("Timezone change rebuilds closed work", optimizedVisits == 20000)
    for operation in 0..<6 {
        switch operation {
        case 0: try sessions.configure(.init(minutes: 45, kind: "shallow")); try sessions.start(objective: "Live")
        case 1: clock.now += 90000
        case 2: try sessions.pause(); clock.now += 90000
        case 3: try sessions.resume(); clock.now += 60000
        case 4: try sessions.finish()
        default: break
        }
        let rows = sessions.records(), snapshot = sessions.snapshot()
        try checks.expect("Live lifecycle matches original totals", cache.totals(rows, revision: sessions.recordsRevision, active: snapshot, now: clock.now) == ShellFormatting.totals(rows, active: snapshot, now: clock.now))
    }
    let reloaded = try makeSessions(storage: BenchmarkStorage([]), clock: clock)
    try checks.expect("External reload with new owner cannot reuse old totals", cache.totals(reloaded.records(), revision: reloaded.recordsRevision, active: reloaded.snapshot(), now: clock.now) == (0, 0))
}
private final class BenchmarkStorage: SessionStorage {
    let rows: [SessionRecord]
    init(_ rows: [SessionRecord]) { self.rows = rows }
    func load() throws -> SessionsArchive { SessionsArchive(configuration: .init(), active: nil, records: rows) }
    func save(_ archive: SessionsArchive) throws {}
}
