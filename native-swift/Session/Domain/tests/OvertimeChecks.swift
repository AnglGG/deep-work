import Foundation
import Sessions

func stamp(_ ms: Double) -> String {
    let format = ISO8601DateFormatter(); format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return format.string(from: Date(timeIntervalSince1970: ms / 1000))
}

final class IdleFixtureClock: SessionIdleClock {
    var now = 1792872000000.0, idleMs = 0.0
    func advance(_ seconds: Double, idle: Double = 0) { now += seconds * 1000; idleMs = idle * 1000 }
}

/// Past its target a timer keeps counting; it stops when Ángel stops it, at its deadline, or after 5 idle minutes
/// (left out of the work).
func overtimeChecks(_ root: URL, _ checks: Checks) throws {
    let clock = IdleFixtureClock(), store = try fixtureStore(root.appendingPathComponent("overtime"))
    let sessions = try makeSessions(storage: store, clock: clock)
    /// Ticks every 10 s like the app does; the Mac goes idle only at the end.
    func run(_ seconds: Double, idle: Double = 0) throws {
        for step in stride(from: 10.0, through: seconds, by: 10) { clock.advance(10, idle: step == seconds ? idle : 0); try sessions.tick() }
    }
    try sessions.configure(SessionConfiguration(minutes: 10))
    try sessions.start(objective: "Pasarse")
    clock.advance(600); try sessions.tick()
    let over = sessions.snapshot().active
    try checks.expect("A timer that reaches its target keeps counting as overtime",
                      over?.phase == "running" && over?.overtimeFromMs == 600000 && over?.mode == "stopwatch" && sessions.records().isEmpty)
    try run(240)
    try checks.expect("Overtime adds to the work", sessions.snapshot().elapsedMs == 840000 && sessions.snapshot().active != nil)
    try run(60, idle: 120)
    try checks.expect("Less than 5 idle minutes keeps it running", sessions.snapshot().active != nil)
    try run(240, idle: 360)
    let closed = sessions.records().first
    try checks.expect("After 5 idle minutes it closes when input stopped, that time left out",
                      sessions.snapshot().active == nil && closed?.elapsedMs == 780000 && closed?.phase == "finished"
                        && closed?.endedAt == stamp(clock.now - 360000))
    let restarted = try makeSessions(storage: store, clock: clock)
    try checks.expect("The overtime's target persists", restarted.records().first?.overtimeFromMs == 600000)

    clock.idleMs = 0
    try sessionPreparation(for: sessions)!.startPrepared(PreparedSession(minutes: 10, kind: "deep", objective: "Antes de la reunión",
        metadata: CalendarSyncFields([:]), deadline: clock.now + 600000))
    clock.advance(600); try sessions.tick()
    try checks.expect("A timer that reaches the next event stops there, with no overtime",
                      sessions.snapshot().active == nil && sessions.records().first?.elapsedMs == 600000 && sessions.records().first?.overtimeFromMs == nil)

    try sessions.configure(SessionConfiguration(minutes: 10))
    try sessions.start(objective: "Idle antes del objetivo")
    clock.advance(600, idle: 900); try sessions.tick()
    clock.advance(1, idle: 900); try sessions.tick()
    try checks.expect("Idle time before the target is never taken out", sessions.snapshot().active == nil && sessions.records().first?.objective == "Idle antes del objetivo" && sessions.records().first?.elapsedMs == 600000)

    clock.idleMs = 0
    try sessions.start(objective: "Quince más")
    clock.advance(600); try sessions.tick()
    try sessions.addTime(minutes: 15)
    let reopened = try makeSessions(storage: store, clock: clock).snapshot().active
    try checks.expect("«+15 min» past the target is still a plain timer after reopening the app",
                      reopened?.mode == "timer" && reopened?.overtimeFromMs == nil && reopened?.targetMs == sessions.snapshot().active?.targetMs)
    try sessions.finish()

    try sessions.start(objective: "Mac dormido")
    clock.advance(600); try sessions.tick()
    try run(30)
    clock.advance(7200); try sessions.tick()
    try checks.expect("A Mac that slept during overtime closes it at the last tick, the sleep not counted",
                      sessions.snapshot().active == nil && sessions.records().first?.elapsedMs == 630000)

    try sessions.start(objective: "Pausa corta")
    clock.advance(600); try sessions.tick()
    try run(20)
    clock.advance(50); try sessions.tick()
    try checks.expect("A 50 s gap between ticks keeps the overtime and its work", sessions.snapshot().active != nil && sessions.snapshot().elapsedMs == 670000)
    try sessions.finish()

    try sessions.start(objective: "Dormido hasta el tope")
    clock.advance(600); try sessions.tick()
    try run(10)
    clock.advance(43200); try sessions.tick()
    try checks.expect("Waking past the 12 h cap closes at the last tick, not at the cap",
                      sessions.snapshot().active == nil && sessions.records().first?.elapsedMs == 610000)

    try sessions.start(objective: "Pausa larga")
    clock.advance(600); try sessions.tick()
    try run(10)
    try sessions.pause(); clock.advance(120); try sessions.resume()
    try run(10)
    try checks.expect("A pause during overtime is not time away: resuming keeps it running",
                      sessions.snapshot().active != nil && sessions.snapshot().elapsedMs == 620000)
    try sessions.finish()
}
