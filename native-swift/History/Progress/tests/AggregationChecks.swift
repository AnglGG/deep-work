import Foundation
import Sessions
import Progress

func aggregationChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("aggregation")
    let store = try FixtureStore(directory), clock = Clock(), settings = Settings(directory)
    let sessions = try makeSessions(storage: store, clock: clock)
    try sessions.start(objective: " Diseñar   APP ")
    clock.now += 60000; try sessions.finish()
    try sessions.start(objective: "diseñar app")
    clock.now += 120000; try sessions.finish()
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let now = { Date(timeIntervalSince1970: clock.now / 1000) }
    let progress = ProgressController(reading: sessions, storage: settings, calendar: calendar, now: now)
    try checks.expect("Objectives merge whitespace and Spanish case", try progress.snapshot().objectives.count == 1 && progress.snapshot().objectives[0].totalMs == 180000)
    let recordedDay = calendar.startOfDay(for: now())
    clock.now += 8 * 86400000
    try checks.expect("Week excludes older saved work", try progress.snapshot().totalMs == 0 && progress.snapshot().objectives.isEmpty)
    try progress.changePeriod("month")
    try checks.expect("Thirty-day period includes older work", try progress.snapshot().objectives.count == 1)
    // Madrid changes its UTC offset inside this interval. Count local days.
    let cutoff = calendar.date(byAdding: .day, value: 30, to: recordedDay)!
    clock.now = cutoff.timeIntervalSince1970 * 1000 - 1000
    try checks.expect("Month still includes the first of thirty local days",
                      try progress.snapshot().objectives.first?.totalMs == 180000)
    clock.now += 1000
    try checks.expect("Month excludes the previous day at local midnight",
                      try progress.snapshot().objectives.isEmpty)
    try progress.changePeriod("today")
    try checks.expect("Today excludes prior local end dates", try progress.snapshot().objectives.isEmpty)
    try progress.changeGoal(by: 30)
    let other = try makeSessions(storage: FixtureStore(directory), clock: clock)
    let restored = ProgressController(reading: other, storage: Settings(directory), calendar: calendar, now: now)
    try checks.expect("Restart reads persisted settings and records", other.records().count == 2 && (try restored.snapshot()).goalMinutes == 210)
}
