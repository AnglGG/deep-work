import Foundation
import Sessions
import Infrastructure

func ruleChecks(_ root: URL, _ checks: Checks) throws {
    let clock = Clock(), storage = Storage()
    let sessions = try makeSessions(storage: storage, clock: clock, identify: { "feature" })
    try sessions.configure(SessionConfiguration(minutes: 1440, mode: "stopwatch", kind: "shallow"))
    try sessions.start(objective: "  Sin límite  ")
    clock.now += 300001
    try sessions.tick()
    try checks.expect("Stopwatch extends provisional segment five minutes", sessions.snapshot().active?.segments?.last?.provisionalEnd == "2026-10-24T20:10:00.001Z")
    clock.now += 3300000
    try checks.expect("Stopwatch floors seconds and formats hours", DurationRules.stopwatch(milliseconds: sessions.snapshot().elapsedMs) == "1:00:00")
    clock.now += 43200000
    try sessions.tick()
    try checks.expect("Late tick finishes at 12 hour boundary", sessions.records().first?.elapsedMs == 43200000 && sessions.records().first?.endedAt == "2026-10-25T08:00:00.000Z")
    try sessions.undoFinish(recordID: "feature")
    try sessions.resume()
    try checks.expect("Undo creates new segment", sessions.snapshot().active?.segments?.count == 2)
    try sessionLifecycle(for: sessions)!.suspend()
    try checks.expect("Suspension at cap finishes", sessions.snapshot().active == nil)
    for mode in ["timer", "stopwatch"] {
        for segmented in [false, true] {
            let store = try legacy(root.appendingPathComponent("\(mode)-\(segmented)"), mode: mode, segmented: segmented)
            clock.now = 1792872060000
            let recovered = try makeSessions(storage: store, clock: clock)
            let running = mode == "stopwatch" && !segmented
            try checks.expect("Legacy recovery \(mode) segmented \(segmented)", recovered.snapshot().active?.phase == (running ? "running" : "paused") && recovered.snapshot().elapsedMs == (running ? 72000 : 12000))
            if !running { try recovered.resume() }
            try recovered.pause()
            try checks.expect("Legacy time survives resume", recovered.snapshot().elapsedMs >= 12000)
        }
    }
    let planStore = Storage()
    let prepared = try makeSessions(storage: planStore, clock: clock)
    let plan = PreparedSession(minutes: 37, kind: "shallow", objective: "Plan validado", metadata: try CalendarSyncFields([:]))
    planStore.fails = true
    do { try sessionPreparation(for: prepared)!.startPrepared(plan); try checks.expect("Prepared write fails", false) }
    catch { try checks.expect("Prepared write rolls back", prepared.snapshot().active == nil && prepared.snapshot().configuration.minutes == 45) }
    planStore.fails = false
    try sessionPreparation(for: prepared)!.startPrepared(plan)
    try checks.expect("Plan starts without replacing preferences", prepared.snapshot().active?.targetMs == 2220000 && prepared.snapshot().active?.kind == "shallow" && prepared.snapshot().configuration.minutes == 45)
    try sessionLifecycle(for: prepared)!.suspend()
    try checks.expect("Lifecycle pauses session", prepared.snapshot().active?.phase == "paused")
    try checks.expect("Exact duration boundaries", DurationRules.parse("1") == 1 && DurationRules.parse("1440") == 1440 && DurationRules.parse("1441") == nil)
}
