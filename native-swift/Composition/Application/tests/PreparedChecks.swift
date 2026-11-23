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

/// A block started from the planner (`rewritesPlan`) becomes what was worked: its first stretch rewrites the block,
/// a pause ends it there, and each resume after a minute or more is its own event. A repeating block never is rewritten.
func rewritePlanChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    func at(_ seconds: Double) -> String { CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000 + seconds)) }
    let begin = at(0)
    var plan = CalendarEvent(eventID: "block", calendarID: "work", title: "Bloque", start: begin, end: at(3600)); plan.colorID = "5"
    service.events = [plan]
    app.calendar.refreshUpcoming()
    try app.commands.startPrepared(try app.calendar.preparedSession(plan, fromSchedule: true, minutes: 60, rewritesPlan: true))
    clock.now += 10 * 60000; try app.commands.pause()
    let block = service.events.first { $0.eventID == "block" }
    try expect("A pause ends the block in Google where the work stopped", service.events.count == 1
        && block.map { $0.start == begin && $0.end == at(0) && $0.title == "Bloque" && $0.isSegment && $0.notes.contains("Previsto: ") && $0.colorID == "5" } == true)
    clock.now += 30000; try app.commands.resume()
    clock.now += 60000; try app.commands.pause()
    try expect("A pause under a minute stretches the same block", service.events.count == 1 && service.events.first?.end == at(0))
    clock.now += 15 * 60000; try app.commands.resume()
    clock.now += 20 * 60000; try app.commands.finish()
    let others = service.events.filter { $0.eventID != "block" }
    try expect("A resume after the pause is its own event, with nothing duplicated", others.count == 1
        && others.first.map { $0.end == at(0) && $0.url.hasPrefix("deepwork://session/") } == true
        && service.events.first { $0.eventID == "block" }?.end == CalendarDates.text(Date(timeIntervalSince1970: (clock.now - 35 * 60000) / 1000)))
    let effects = service.effects; try app.calendar.synchronize()
    try expect("Synchronizing again writes nothing", service.effects == effects)

    var series = CalendarEvent(eventID: "series", calendarID: "work", title: "Cada día", start: at(0), end: at(3600)); series.recurrent = true
    service.events = [series]
    app.calendar.refreshUpcoming()
    try app.commands.startPrepared(try app.calendar.preparedSession(series, fromSchedule: true, minutes: 60, rewritesPlan: true))
    clock.now += 5 * 60000; try app.commands.finish()
    try expect("A repeating block is never rewritten: its stretch goes apart", service.events.contains(series) && service.events.count == 2)
}
