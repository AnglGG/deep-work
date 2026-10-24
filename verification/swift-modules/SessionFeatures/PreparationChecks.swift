import AppKit
import Sessions
@testable import SessionUI

private final class PlanSource: SessionPreparationSource {
    var plan: PreparedSession?
    var requests = 0
    func revalidate() throws -> PreparedSession? { requests += 1; return plan }
}
func preparationChecks(_ checks: Checks) throws {
    let sessions = try makeSessions(storage:Storage(), clock:Clock())
    let screen = try SessionScreen(commands:sessions, reading:sessions, dark:false)
    let source = PlanSource()
    source.plan = PreparedSession(minutes:29, kind:"shallow", objective:"Bloque", metadata:try CalendarSyncFields([:]))
    screen.connectPreparation(source, commands:sessionPreparation(for:sessions))
    screen.showPreparation(source.plan)
    try checks.expect("Validated plan previews duration without changing preferences", screen.dial.clockText == "29:00" && sessions.snapshot().configuration.minutes == 45 && !screen.dial.acceptsFirstResponder)
    source.plan = nil
    screen.buttons["start"]!.performClick(nil)
    try checks.expect("Expired plan cannot start from cached preview", source.requests == 1 && sessions.snapshot().active == nil)
    source.plan = PreparedSession(minutes:31, kind:"deep", objective:"Revalidado", metadata:try CalendarSyncFields([:]))
    screen.buttons["start"]!.performClick(nil)
    try checks.expect("Start handler uses freshly revalidated plan", source.requests == 2 && sessions.snapshot().active?.objective == "Revalidado" && sessions.snapshot().active?.targetMs == 1860000)
}
