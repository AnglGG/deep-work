import Foundation
import Sessions

func extensionChecks(_ root: URL, _ checks: Checks) throws {
    let clock = FixtureClock(), store = try fixtureStore(root.appendingPathComponent("extensions"))
    let failing = FailingStorage(store)
    let sessions = try makeSessions(storage: failing, clock: clock)
    let deadline = clock.now + 1800000
    try sessionPreparation(for: sessions)!.startPrepared(PreparedSession(minutes: 30, kind: "deep", objective: "Límite", metadata: CalendarSyncFields([:]), deadline: deadline))
    clock.advance(600); try sessions.pause(); clock.advance(600); try sessions.resume()
    clock.advance(900); try sessions.tick()
    let closed = sessions.records()[0]
    try checks.expect("Deadline excludes pauses and overrun", closed.elapsedMs == 1200000 && closed.endedAt != nil && sessions.snapshot().active == nil)
    clock.advance(120)
    failing.fails = true
    do { try sessions.extend(recordID: closed.id, minutes: 5) } catch {}
    try checks.expect("Failed extension keeps closed record", sessions.records() == [closed] && sessions.snapshot().active == nil)
    failing.fails = false
    try sessions.extend(recordID: closed.id, minutes: 5)
    try checks.expect("Extension retains identity and excludes decision time", sessions.snapshot().active?.id == closed.id && sessions.snapshot().elapsedMs == 1200000 && sessions.records().isEmpty && sessions.snapshot().active?.segments?.count == 3)
    clock.advance(300); try sessions.tick()
    try checks.expect("An extension that reaches its new target goes into overtime", sessions.snapshot().active?.overtimeFromMs == 1500000)
    try sessions.finish()
    try checks.expect("Extension saves one record and measured time", sessions.records().count == 1 && sessions.records()[0].elapsedMs == 1500000)
    let restarted = try makeSessions(storage: store, clock: clock)
    try checks.expect("Extension persists without stale deadline", restarted.records()[0].deadline == nil && restarted.records()[0].id == closed.id)
    try sessionPreparation(for: restarted)!.startPrepared(PreparedSession(minutes: 10, kind: "deep", objective: "Pausa", metadata: CalendarSyncFields([:]), deadline: clock.now + 600000))
    clock.advance(60); try restarted.pause(); clock.advance(600)
    let restored = try makeSessions(storage: store, clock: clock); try restored.tick()
    try checks.expect("Paused deadline survives restart and closes without inventing time", restored.snapshot().active == nil && restored.records()[0].elapsedMs == 60000)
    // «+15 min» while paused moves the deadline out too, so resuming past the old deadline keeps the session open.
    try sessionPreparation(for: restored)!.startPrepared(PreparedSession(minutes: 10, kind: "deep", objective: "Pausa +15", metadata: CalendarSyncFields([:]), deadline: clock.now + 600000))
    clock.advance(60); try restored.pause()
    try restored.addTime(minutes: 15)
    clock.advance(600); try restored.resume()
    try checks.expect("Adding time while paused shifts deadline so resuming stays running",
        restored.snapshot().active?.phase == "running" && restored.snapshot().active?.targetMs == 25 * 60000)
    // Retargeting widens, narrows, enters overtime when shortened past now, and exits overtime when widened again.
    let baseNow = clock.now
    try restored.retarget(endAtMs: baseNow + 45 * 60000, objective: "Bloque ampliado")
    try checks.expect("Retargeting widens target and updates objective",
        restored.snapshot().active?.objective == "Bloque ampliado" && restored.snapshot().remainingMs == 45 * 60000)
    try restored.retarget(endAtMs: baseNow + 10 * 60000, objective: nil)
    try checks.expect("Retargeting narrows target immediately",
        restored.snapshot().remainingMs == 10 * 60000)
    try restored.retarget(endAtMs: baseNow - 60000, objective: nil)
    try checks.expect("Retargeting into the past enters overtime",
        restored.snapshot().active?.mode == "stopwatch" && restored.snapshot().active?.overtimeFromMs != nil)
    try restored.retarget(endAtMs: baseNow + 20 * 60000, objective: nil)
    try checks.expect("Retargeting forward from overtime restores countdown timer",
        restored.snapshot().active?.mode == "timer" && restored.snapshot().active?.overtimeFromMs == nil
            && restored.snapshot().remainingMs == 20 * 60000)
}
