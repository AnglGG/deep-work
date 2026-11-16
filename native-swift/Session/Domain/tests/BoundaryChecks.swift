import Foundation
import Sessions
import Infrastructure

func boundaryChecks(_ root: URL, _ checks: Checks) throws {
    try checks.expect("Pure duration rules retain custom range and drag snapping",
        DurationRules.step(1440, direction: 1, precise: false) == 1440 &&
        DurationRules.step(2, direction: -1, precise: true) == 1 &&
        DurationRules.drag(from: 38, degrees: 24) == 50)
    let clock = FixtureClock()
    let storage = FailingStorage(try fixtureStore(root.appendingPathComponent("boundary")))
    let sessions = try makeSessions(storage: storage, clock: clock)
    try sessions.configure(SessionConfiguration(minutes: 1))
    storage.fails = true
    do { try sessions.start(objective: "failed"); try checks.expect("Start write must fail", false) }
    catch { try checks.expect("Start rolls back on write failure", sessions.snapshot().active == nil) }
    storage.fails = false
    try sessions.start(objective: "Timed")
    clock.advance(70)
    try sessions.tick()
    try checks.expect("A delayed tick puts the timer into overtime from its target, the delay not counted",
                      sessions.snapshot().active?.overtimeFromMs == 60000 && sessions.snapshot().elapsedMs == 60000)
    try sessions.finish()
    try checks.expect("Finishing the overtime keeps the measured time", sessions.records().first?.elapsedMs == 60000)
    try sessions.configure(SessionConfiguration(mode: "stopwatch"))
    try sessions.start(objective: "Stopwatch")
    clock.advance(50000)
    try sessions.tick()
    try checks.expect("Stopwatch safety cap is twelve hours", sessions.records().first?.elapsedMs == 43200000)
    do { try sessions.configure(SessionConfiguration(minutes: 1441)); try checks.expect("Invalid duration must fail", false) }
    catch { try checks.expect("Invalid duration leaves configuration unchanged", sessions.snapshot().configuration.minutes == 45) }
}
