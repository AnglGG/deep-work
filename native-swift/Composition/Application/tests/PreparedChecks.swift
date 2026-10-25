import Foundation
import Sessions
import NativeApp
import CalendarDomain

func preparedChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    let start = CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000))
    let end = CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000 + 3600))
    let plan = CalendarEvent(eventID: "plan", calendarID: "work", title: "Previsto", start: start, end: end)
    service.events = [plan]
    app.calendar.refreshUpcoming()
    try app.commands.configure(SessionConfiguration(minutes: 137, mode: "stopwatch", kind: "shallow"))
    let prepared = try app.calendar.preparedSession(plan)
    try app.commands.startPrepared(prepared)
    let persisted = try app.document.sessions().load()
    try expect("Plan and active session persist in the same start", persisted.active?.calendarSync?.values["plannedEvent"] != nil)
    try expect("Prepared start preserves free duration and mode", persisted.configuration.minutes == 137 && persisted.configuration.mode == "stopwatch")
    try expect("Prepared start does not rewrite plan", service.events.contains(plan) && service.events.count == 2)
    clock.now += 65000; try app.commands.finish()
    try expect("Prepared close preserves original plan", service.events.contains(plan) && service.events.count == 2)
    let entry = app.calendar.segments[0]
    try app.calendar.editSegment(entry, title: "Editado", start: entry.event.start, end: entry.event.end)
    var rejected = false
    do { try app.calendar.editSegment(entry, title: "Obsoleto", start: entry.event.start, end: entry.event.end) }
    catch { rejected = true }
    try expect("Segment adapter rejects stale version", rejected)
    try app.calendar.undo()
    try expect("Calendar segment undo uses History receipt", app.sessions.records()[0].objective == "Previsto")
}
