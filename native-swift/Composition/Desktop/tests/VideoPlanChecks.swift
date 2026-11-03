import AppKit
import DesktopComposition
import NativeApp
import CalendarDomain
import Sessions
@testable import CalendarUI
@testable import HistoryUI

@MainActor func videoPlanChecks(_ app: DesktopApplication, _ service: CalendarServiceFake, _ clock: Clock,
                               _ personalPNG: URL, _ check: (String,Bool) throws -> Void) throws {
    let runtime = app.runtime
    let a = CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000+900))
    let b = CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000+2700))
    let plan = try runtime.calendar.create(title:"Chosen block",start:a,end:b,kind:"shallow")
    app.shell.navigate(.calendar); app.calendar.refresh(); app.shell.view.layoutSubtreeIfNeeded()
    let node = app.calendar.timeline.nodes.first { $0.event.eventID == plan.eventID }!
    let point = node.convert(NSPoint(x:node.bounds.midX,y:node.bounds.midY),to:nil)
    let target = app.shell.view.hitTest(app.shell.view.superview!.convert(point,from:nil))
    try check("Chosen Calendar block receives actual host hit", target === node)
    func mouse(_ type:NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:2,windowNumber:node.window!.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!
    }
    target?.mouseDown(with:mouse(.leftMouseDown)); target?.mouseUp(with:mouse(.leftMouseUp))
    try check("Calendar selection exposes start without an editor", app.calendar.editor == nil && app.calendar.selected?.eventID == plan.eventID)
    app.shell.view.layoutSubtreeIfNeeded()
    clickLocally(app.calendar.buttons["start-plan"]!)
    try check("Calendar detail starts one linked shallow session and opens Session", app.shell.destination == .session && runtime.sessions.snapshot().active?.kind == "shallow" && runtime.sessions.snapshot().active?.targetMs == 1800000)
    try check("Chosen start keeps original plan unchanged", service.events.contains { $0.eventID == plan.eventID && $0.start == a && $0.end == b && $0.title == "Chosen block" })
    app.shell.navigate(.calendar); app.calendar.registerWork()
    try check("Past-work classification remains enabled beside an active session", app.calendar.editor?.kind.isEnabled == true)
    app.calendar.closeEditor(); app.calendar.openEditor(nil)
    try check("New-plan classification remains enabled beside an active session", app.calendar.editor?.kind.isEnabled == true)
    app.calendar.closeEditor(); app.shell.navigate(.session)
    let id = runtime.sessions.snapshot().active!.id
    clock.now += 1000; try runtime.commands.pause(); try runtime.commands.finish()
    app.shell.navigate(.history); app.history.refresh(); app.shell.view.layoutSubtreeIfNeeded()
    clickLocally(find("Detalles",in:app.history)!); app.shell.view.layoutSubtreeIfNeeded()
    clickLocally(find("Eliminar",in:app.history)!)
    try check("Brief linked session can be deleted from simple History", !runtime.sessions.records().contains { $0.id == id })
    app.history.undoLastChange()
    try check("History undo restores same linked identity and kind", runtime.sessions.records().contains { $0.id == id && $0.kind == "shallow" && $0.calendarSync?.values["plannedEvent"] != nil })
    _ = try runtime.history.delete(id:id)
    app.shell.navigate(.calendar); app.calendar.openEditor(plan)
    let stale = app.calendar.editor!
    service.events[service.events.firstIndex { $0.eventID == plan.eventID }!].title = "External change"
    app.shell.view.layoutSubtreeIfNeeded(); clickLocally(stale.controls[3])
    try check("External change rejects stale start without losing draft", runtime.sessions.snapshot().active == nil && app.calendar.editor === stale && stale.title.stringValue == plan.title && !stale.message.isEmpty)
    stale.cancelOperation(nil)
    let personal = try runtime.calendar.create(title:"Chosen block",start:CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000-1800)),end:CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000-600)),kind:"personal")
    app.calendar.openEditor(personal); app.shell.view.layoutSubtreeIfNeeded()
    let detail = app.calendar.editor!
    try check("Non-work detail has no work start action", detail.controls[3].isHidden && runtime.calendar.workKind(personal) == "personal" && runtime.calendar.workKind(plan) == "shallow")
    detail.outcome.selectItem(at:1); clickLocally(detail.controls[0])
    try check("Marking personal activity occurred adds no work", runtime.sessions.records().isEmpty && runtime.calendar.plans().first { $0.key == personal.planKey }?.outcome == "complete")
    app.calendar.openEditor(personal); app.shell.view.layoutSubtreeIfNeeded()
    try check("Saved result is unambiguous on reopening detail", app.calendar.editor?.outcome.indexOfSelectedItem == 1 && app.calendar.editor?.kind.indexOfSelectedItem == 2)
    try snapshot(app.shell.view,personalPNG)
    app.calendar.closeEditor(); app.shell.navigate(.session)
}
