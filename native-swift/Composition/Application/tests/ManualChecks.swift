import Foundation
import NativeApp
import Sessions
import CalendarDomain

func manualChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let localRoot = root.appendingPathComponent("local-only")
    try FileManager.default.createDirectory(at:localRoot,withIntermediateDirectories:true)
    let localClock = Clock(), localService = Service(localRoot)
    let local = try NativeRuntime(directory:localRoot.appendingPathComponent("state"),clock:localClock,service:localService)
    let past = Date(timeIntervalSince1970:localClock.now/1000-86400)
    _ = try local.history.register(ManualWork(id:"local-manual",start:CalendarDates.text(past.addingTimeInterval(-1800)),end:CalendarDates.text(past),kind:"shallow",objective:"Local past work",elapsedMs:600000))
    try expect("Manual work without Calendar connection remains visible locally", local.sessions.records().count == 1 && localService.events.isEmpty)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    let a = CalendarDates.text(Date(timeIntervalSince1970: clock.now/1000-7200))
    let b = CalendarDates.text(Date(timeIntervalSince1970: clock.now/1000-3600))
    let receipt = try app.history.register(ManualWork(id:"manual-integration",start:a,end:b,kind:"shallow",objective:"Registered work",elapsedMs:1200000))
    try expect("Manual work real owner and lane agree on effective time", app.sessions.records().count == 1 && app.sessions.records()[0].elapsedMs == 1200000)
    try expect("Manual sync creates actual marker only, no fabricated plan", service.events.count == 1 && app.calendar.plans().isEmpty)
    let effects = service.effects
    _ = try app.history.register(ManualWork(id:"manual-integration",start:a,end:b,kind:"shallow",objective:"Registered work",elapsedMs:1200000))
    try expect("Manual retry no journal and no external duplicate", service.effects == effects && app.sessions.records().count == 1 && (try app.document.historyJournal().pendingHistoryMutations()).isEmpty)
    let reopened = try NativeRuntime(directory:root.appendingPathComponent("state"),clock:clock,service:service)
    reopened.calendar.refresh()
    try expect("Manual restart keeps explicit time across record and lane", reopened.sessions.records()[0].elapsedMs == 1200000)
    let work = ManualWork(id:"manual-integration",start:a,end:b,kind:"shallow",objective:"Registered work",elapsedMs:1200000)
    _ = try reopened.history.register(work)
    try expect("Retry after reopen remains idempotent", service.effects == effects && (try reopened.document.historyJournal().pendingHistoryMutations()).isEmpty)
    _ = try app.history.undo(receipt)
    try expect("Manual undo compensates real marker by identity", app.sessions.records().isEmpty && service.events.isEmpty)
    let personal = try app.calendar.create(title:"Personal activity",start:a,end:b,kind:"personal")
    try app.calendar.updatePlan(personal,outcome:"complete")
    try expect("Non-work completion never creates work", app.sessions.records().isEmpty && app.calendar.workKind(personal) == "personal")
    try app.commands.start(objective:"Active session stays intact")
    let active = app.sessions.snapshot().active!
    let future = CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000+3600))
    let futureEnd = CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000+5400))
    let newPlan = try app.calendar.create(title:"New unrelated plan",start:future,end:futureEnd,kind:"shallow")
    try expect("New classified plan does not alter active session", app.calendar.workKind(newPlan) == "shallow" && app.sessions.snapshot().active?.id == active.id && app.sessions.snapshot().active?.kind == active.kind)
    _ = try app.history.register(ManualWork(id:"manual-while-active",start:a,end:b,kind:"shallow",objective:"Past work during active session",elapsedMs:600000))
    try expect("Nonoverlapping past registration preserves active identity", app.sessions.snapshot().active?.id == active.id && app.sessions.records().first?.kind == "shallow")
    try app.commands.pause(); try app.commands.finish()
    do { _ = try app.calendar.prepareStart(personal); throw NSError(domain:"nonwork started",code:1) }
    catch let error as CalendarFailure { try expect("Non-work public start rejected", !error.localizedDescription.isEmpty) }
}
