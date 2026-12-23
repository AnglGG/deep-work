import Foundation
import Sessions

/// «Eliminar»: the session goes without a record (nothing for history, calendar or totals) and «Deshacer» brings back
/// the same record, so a paused session keeps its exact time and a running one keeps counting from its start.
func discardChecks(_ root: URL, _ checks: Checks) throws {
    let clock = FixtureClock(), store = try fixtureStore(root.appendingPathComponent("discard"))
    let sessions = try makeSessions(storage: store, clock: clock)
    guard let discard = sessionDiscard(for: sessions) else { try checks.expect("Sessions offer discard", false); return }
    try checks.expect("Nothing to discard without a session", (try? discard.discard()) == nil)
    try sessions.configure(SessionConfiguration(minutes: 30))
    try sessions.start(objective: "Borrar esta")
    clock.advance(300); try sessions.pause()
    let paused = sessions.snapshot()
    let receipt = try discard.discard()
    clock.advance(20)
    let reloaded = try makeSessions(storage: store, clock: clock)
    try checks.expect("Discard leaves no active session and no record, also on disk",
                      sessions.snapshot().active == nil && sessions.records().isEmpty
                        && reloaded.snapshot().active == nil && reloaded.records().isEmpty)
    try discard.restore(receipt)
    let back = sessions.snapshot()
    try checks.expect("Undo restores the paused session with its exact elapsed time and state",
                      back.active?.id == paused.active?.id && back.active?.phase == "paused" && back.elapsedMs == paused.elapsedMs
                        && back.remainingMs == paused.remainingMs && back.active?.segments?.count == paused.active?.segments?.count
                        && sessions.records().isEmpty)
    try checks.expect("Undo persists the session", try makeSessions(storage: store, clock: clock).snapshot().active?.id == paused.active?.id)
    try checks.expect("A second undo of the same receipt is refused", (try? discard.restore(receipt)) == nil)

    try sessions.resume()
    clock.advance(60)
    let running = sessions.snapshot()
    let second = try discard.discard()
    try discard.restore(second)
    try checks.expect("Undo of a running session keeps it running from the same start (same record)",
                      sessions.snapshot().active?.phase == "running" && sessions.snapshot().elapsedMs == running.elapsedMs
                        && sessions.snapshot().active?.startedAt == running.active?.startedAt)
    clock.advance(60)
    let worked = sessions.snapshot().elapsedMs, late = try discard.discard()
    clock.advance(3 * 3600); try discard.restore(late)
    try checks.expect("Undone hours later it comes back paused with the time it had: nobody worked in between",
                      sessions.snapshot().active?.phase == "paused" && sessions.snapshot().elapsedMs == worked && sessions.records().isEmpty)
    try sessions.resume(); clock.advance(5)
    try checks.expect("…and goes on from there", sessions.snapshot().elapsedMs == worked + 5000)
    let third = try discard.discard()
    try sessions.start(objective: "Otra")
    try checks.expect("Undo is refused once another session started", (try? discard.restore(third)) == nil
                      && sessions.snapshot().active?.objective == "Otra")
}
