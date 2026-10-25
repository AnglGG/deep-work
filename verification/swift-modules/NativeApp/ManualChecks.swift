import Foundation
import NativeApp
import Sessions
import CalendarDomain

func manualChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    let a = CalendarDates.text(Date(timeIntervalSince1970: clock.now/1000-7200))
    let b = CalendarDates.text(Date(timeIntervalSince1970: clock.now/1000-3600))
    try app.calendar.registerWork(id:"manual-integration",start:a,end:b,kind:"shallow",title:"Registered work",elapsedMs:1200000)
    try expect("Manual work real owner and lane agree on effective time", app.sessions.records().count == 1 && app.sessions.records()[0].elapsedMs == 1200000 && app.calendar.segments.first?.elapsedMs == 1200000)
    try expect("Manual sync creates actual marker only, no fabricated plan", service.events.count == 1 && app.calendar.plans().isEmpty)
    let effects = service.effects
    try app.calendar.registerWork(id:"manual-integration",start:a,end:b,kind:"shallow",title:"Registered work",elapsedMs:1200000)
    try expect("Manual retry no journal and no external duplicate", service.effects == effects && app.sessions.records().count == 1 && (try app.document.historyJournal().pendingHistoryMutations()).isEmpty)
    let reopened = try NativeRuntime(directory:root.appendingPathComponent("state"),clock:clock,service:service)
    reopened.calendar.refresh()
    try expect("Manual restart keeps explicit time across record and lane", reopened.sessions.records()[0].elapsedMs == 1200000 && reopened.calendar.segments.first?.elapsedMs == 1200000)
    let work = ManualWork(id:"manual-integration",start:a,end:b,kind:"shallow",objective:"Registered work",elapsedMs:1200000)
    _ = try reopened.history.register(work)
    try expect("Retry after reopen remains idempotent", service.effects == effects && (try reopened.document.historyJournal().pendingHistoryMutations()).isEmpty)
    try app.calendar.undo()
    try expect("Manual undo compensates real marker by identity", app.sessions.records().isEmpty && service.events.isEmpty)
    let personal = try app.calendar.create(title:"Personal activity",start:a,end:b,kind:"personal")
    try app.calendar.updatePlan(personal,outcome:"complete")
    try expect("Non-work completion never creates work", app.sessions.records().isEmpty && app.calendar.workKind(personal) == "personal" && app.calendar.priorityProgress.total == 0)
    do { _ = try app.calendar.prepareStart(personal,fromSchedule:true); throw NSError(domain:"nonwork started",code:1) }
    catch let error as CalendarFailure { try expect("Non-work public start rejected", !error.localizedDescription.isEmpty) }
}
