import Foundation
import Sessions
import Infrastructure

func lifecycleChecks(_ root: URL, _ checks: Checks) throws {
    let clock = FixtureClock()
    let directory = root.appendingPathComponent("lifecycle")
    let storage = FailingStorage(try fixtureStore(directory))
    let sessions = try makeSessions(storage: storage, clock: clock, identify: { "native-fixture" })
    try sessions.configure(SessionConfiguration(minutes: 37, kind: "shallow"))
    let loaded = try storage.load()
    try checks.expect("Configuration persists", loaded.configuration.minutes == 37)
    try sessions.start(objective: "  Primer recorrido  ")
    try checks.expect("Start trims objective and creates segment", sessions.snapshot().active?.objective == "Primer recorrido" && sessions.snapshot().active?.segments?.count == 1)
    clock.advance(12)
    try sessions.pause()
    try checks.expect("Pause freezes effective time", sessions.snapshot().elapsedMs == 12000)
    clock.advance(59)
    try sessions.resume()
    clock.advance(3)
    try sessions.pause()
    try checks.expect("Short pause merges without counting downtime", sessions.snapshot().active?.segments?.count == 1 && sessions.snapshot().elapsedMs == 15000)
    clock.advance(60)
    try sessions.resume()
    clock.advance(4)
    try sessions.checkpoint()
    let recovered = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: clock)
    try checks.expect("Recovery pauses at acknowledged checkpoint", recovered.snapshot().active?.phase == "paused" && recovered.snapshot().elapsedMs == 19000)
    try checks.expect("Long pause creates a separate segment", recovered.snapshot().active?.segments?.count == 2)
    storage.fails = true
    do { try sessions.finish(); try checks.expect("Write failure surfaced", false) }
    catch { try checks.expect("Write failure retains active and no duplicate history", sessions.snapshot().active?.phase == "paused" && sessions.records().isEmpty) }
    storage.fails = false
    try sessions.finish()
    try checks.expect("Finish saves once and clears active", sessions.snapshot().active == nil && sessions.records().count == 1)
    let restored = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: clock)
    try checks.expect("Saved record restores with effective time and kind", restored.records().first?.elapsedMs == 19000 && restored.records().first?.kind == "shallow")
    let data = try Data(contentsOf: directory.appendingPathComponent("state.json"))
    let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    try checks.expect("JSON version, unrelated preferences and unknown fields survive", json["version"] as? Int == 1 && json["fixtureUnknown"] != nil && (json["settings"] as? [String: Any])?["calendarPlans"] != nil && json["calendarDeletions"] != nil)
    try checks.expect("Exact duration rejects invalid text", DurationRules.parse("1440") == 1440 && DurationRules.parse("1.5") == nil && DurationRules.parse("0") == nil)
}
