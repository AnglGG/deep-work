import Foundation
import Sessions
import CalendarDomain

func executionChecks(_ checks: Checks) throws {
    let storage = MemorySessions(), settings = MemorySettings(), service = Service(), clock = Clock()
    let sessions = try makeSessions(storage: storage, clock: clock)
    let calendar = try controller(settings, service, sessions, clock)
    let original = event(minutes: 60); service.events = [original]; calendar.refresh()
    clock.now += 1800000
    let plan = try calendar.preparedSession(original, fromSchedule: true)
    try checks.check("Starting late retains full planned duration", plan.minutes == 60)
    try sessionPreparation(for: sessions)!.startPrepared(plan)
    clock.now += 600000; try sessions.pause()
    try checks.check("Pause leaves the plan open with effective time", calendar.plans().first?.isOpen == true && calendar.plans().first?.outcome == nil && calendar.plans().first?.elapsedMs == 600000)
    try sessions.finish()
    try checks.check("Early finish completes the plan without rewriting it", calendar.plans().first?.outcome == "complete" && service.events == [original])
    let id = sessions.records()[0].id
    let restored = try makeSessions(storage: storage, clock: clock)
    let reopened = try controller(settings, service, restored, clock); reopened.refresh()
    try checks.check("Completion and original schedule survive restart", reopened.plans().first?.outcome == "complete" && reopened.plans().first?.event == original)
    try sessions.undoFinish(recordID: id)
    try checks.check("Undo reopens the same plan", calendar.plans().first?.isOpen == true && calendar.plans().first?.outcome == nil)
    try sessions.finish(); try calendar.updatePlan(original, outcome: "partial")
    try checks.check("Manual correction overrides derived completion", calendar.plans().first?.outcome == "partial")
    try calendar.associate(sessionID: id, with: nil, expectedPlanKey: original.planKey)
    try checks.check("Unlink preserves time", calendar.plans().first?.elapsedMs == 0 && sessions.records()[0].elapsedMs == 600000)
    try checks.rejects("Stale association cannot overwrite a newer link") { try calendar.associate(sessionID: id, with: original, expectedPlanKey: original.planKey) }
    try calendar.associate(sessionID: id, with: original, expectedPlanKey: nil)
    try checks.check("Association restores original effective time", calendar.plans().first?.elapsedMs == 600000)
    let moved = try calendar.edit(original, title: original.title, start: CalendarDates.text(CalendarDates.parse(original.start)!.addingTimeInterval(86400)), end: CalendarDates.text(CalendarDates.parse(original.end)!.addingTimeInterval(86400)))
    try checks.check("Rescheduling preserves today's original plan", calendar.plans().contains { $0.event == original } && service.events == [moved])
    calendar.setRange(CalendarDates.parse(moved.start)!, week: false); calendar.refreshSchedule()
    try checks.check("Rescheduled plan also appears on its new day", calendar.plans().first?.event == moved)
    calendar.setRange(CalendarDates.parse(original.start)!, week: false); calendar.refreshSchedule()
    try checks.check("Visiting the new day never replaces the stored original", calendar.plans().first?.event == original)
}
