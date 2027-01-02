import AppKit
@testable import DesktopComposition
import CalendarDomain
import RoutinesDomain
import Sessions
@testable import SyncDomain
import TasksDomain
@testable import PlannerUI

private final class Slate: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

/// The iPhone's orders against the composed organizer with its fakes: Todoist, Google and the session engine.
@MainActor func organizerSyncChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root), organizer = fixture.organizer, service = fixture.service, source = fixture.source, clock = fixture.clock
    defer { organizer.stopSync() }
    func hour(_ h: Double) -> Date { fixture.today.addingTimeInterval(h * 3600) }
    func span(_ a: Double, _ b: Double) -> SyncSpan { SyncSpan(start: hour(a), end: hour(b)) }
    func stand(at h: Double) { clock.now = hour(h).timeIntervalSince1970 * 1000 }
    stand(at: 9)
    let day = RoutineDays.key(hour(9), .current), next = OrganizerFixture.day(hour(9), 1)
    var meeting = fixture.event("Daily", hour(9.5), hour(10), foreign: true); meeting.notes = "SECRETO-notas"; meeting.location = "Zoom: https://us02web.zoom.us/j/123?pwd=abc"
    meeting.attendees = [CalendarAttendee(email: "SECRETO@example.com", name: "SECRETO")]
    var plain = fixture.event("Conectar pagos", hour(10), hour(12)); plain.notes = "SECRETO-propias"; plain.colorID = "3"
    service.events = [meeting, plain]
    source.items["t1"]?.notes = "SECRETO-tarea"
    guard try fixture.start() else { throw NSError(domain: "organizer did not start", code: 1) }
    try check("sync: off by default, nothing written", organizer.sync == nil && !FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("sync").path))

    let shelf = MemorySyncTransport()
    let phone = try SyncClient(transport: shelf, queue: Slate(), photo: Slate(), now: { Date(timeIntervalSince1970: clock.now / 1000) })
    func wait(_ work: @escaping @MainActor () async -> Void) { var over = false; Task { await work(); over = true }; spin(timeout: 20) { over } }
    func round() { wait { await phone.sync(); await organizer.sync!.desk.sync(); await phone.sync(); await organizer.sync!.desk.sync() } }
    func title(_ id: String) -> String { source.items.values.filter { $0.title == id }.map(\.title).joined(separator: ",") }
    // macOS says nothing of this Mac's calendars and one of the chosen is not known: Google's day is seen, and it is not a whole one.
    let chosen = organizer.runtime.calendar.settings.visibleIDs
    try organizer.runtime.calendar.configure(enabled: true, visibleIDs: chosen + ["solo-del-mac"]); service.gap = .silent
    organizer.render()
    try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 2
    round()
    var early: Data?; wait { early = try? await shelf.photo() }
    try check("sync: a day that lacks calendars of this Mac does not go to the iPhone nor is planned on, and it says why", early == nil && organizer.sync!.unready != nil && !organizer.canPlan
        && organizer.calendarQuery.events.contains { $0.title == "Conectar pagos" } && organizer.screen.detail.contains("faltan calendarios que elegiste") && organizer.screen.planner.emptyAction == nil)
    // What was read of Google can be used, and what cannot be done says the true reason instead of opening Ajustes, where there is nothing to set.
    var opened = 0; let settings = organizer.screen.onSettings; organizer.screen.onSettings = { opened += 1 }
    let ready = organizer.event(plain.eventID).flatMap { try? organizer.runtime.calendar.prepareStart($0) }
    organizer.calendarSetup(); organizer.screen.onSettings = settings
    try check("sync: its blocks can be started meanwhile, and planning says why it cannot", ready?.objective == "Conectar pagos" && opened == 0 && shellNotice(fixture).contains("macOS no contesta"))
    func dayWhole(_ yes: Bool) throws { service.gap = yes ? nil : .silent; try organizer.runtime.calendar.configure(enabled: true, visibleIDs: chosen + (yes ? [] : ["solo-del-mac"])); organizer.render() }
    try dayWhole(true); round()
    // It happens later too: what the iPhone asks waits, and is done when macOS answers.
    try dayWhole(false)
    let waited = try phone.perform([.createBlock(id: "espera", title: "Espera", span: span(21, 22), tasks: [])]); round()
    let waits = phone.pending.count == 1 && phone.notices.isEmpty && !service.events.contains { $0.title == "Espera" }
    try dayWhole(true); round()
    try check("sync: a block from the iPhone waits while calendars of this Mac are missing, and is made after", waits && phone.pending.isEmpty && phone.notices.isEmpty && phone.outcome(of: waited.id) == .done && service.events.contains { $0.title == "Espera" })
    try phone.undo(waited.id); round()
    var photo = Data(); wait { photo = (try? await shelf.photo()) ?? Data() }
    let text = String(decoding: photo, as: UTF8.self)
    try check("sync: the photo has the open tasks and the day", phone.picture.tasks.count == 5 && phone.picture.tasks.first { $0.title == "Preparar demo" }?.due == SyncDue(day: next)
        && phone.picture.blocks.map(\.title) == ["Daily", "Conectar pagos"] && phone.picture.blocks.map(\.own) == [false, true] && phone.picture.blocks.map(\.movable) == [false, true])
    try check("sync: no notes or guests leave the Mac; of links, only the meeting's, whole: without its pwd Zoom does not let him in", !text.isEmpty && !text.contains("SECRETO") && !text.contains("deepwork://")
        && phone.picture.blocks.map(\.meet) == ["https://us02web.zoom.us/j/123?pwd=abc", nil])

    // Tasks.
    let made = try phone.perform([.createTask(id: "phone-1", title: "Llamar a Marta", due: SyncDue(day: day))]); round()
    try check("sync: written down on the phone, it is in Todoist once with its date and its id", title("Llamar a Marta") == "Llamar a Marta" && organizer.tasks.item(id: "phone-1")?.due?.date == day
        && phone.pending.isEmpty && phone.picture == organizer.sync!.picture() && phone.outcome(of: made.id) == .done)
    try phone.perform([.completeTask(id: "phone-1", done: true)]); round()
    try check("sync: done in its origin and in what was done today", organizer.tasks.item(id: "phone-1")?.completed == true && phone.picture.doneToday.map(\.id) == ["phone-1"] && !phone.picture.tasks.contains { $0.id == "phone-1" })
    try phone.perform([.completeTask(id: "phone-1", done: false)]); round()
    try check("sync: reopened from there", organizer.tasks.item(id: "phone-1")?.completed == false && phone.picture.doneToday.isEmpty)
    try phone.undo(made.id); round()
    try check("sync: undoing the note takes it away", title("Llamar a Marta") == "" && phone.notices.isEmpty)
    let linked = try phone.perform([.createTask(id: "phone-link", title: "Leer esto", due: nil, detail: SyncTaskDetail(link: "https://ana:clave@a.es/b?token=1&p=2"))]); round()
    try check("sync: a link from the phone is saved in the task's notes, cleaned here too, and comes back in the photo", source.items.values.first { $0.title == "Leer esto" }?.notes == "https://a.es/b?p=2"
        && phone.picture.tasks.first { $0.id == "phone-link" }?.link == "https://a.es/b?p=2")
    try phone.undo(linked.id); round()
    source.items["t5"]?.notes = "file:///Users/ana/privado.pdf"; wait { await organizer.refresh() }; round()
    try check("sync: a file of the Mac is not sent", organizer.tasks.item(id: fixture.taskID("t5"))?.link != nil && phone.picture.tasks.allSatisfy { $0.link == nil })
    source.items["t4"]?.repeats = "every day"; wait { await organizer.refresh() }; round()
    try check("sync: the phone knows which task Todoist repeats, whose day it would refuse to change", phone.picture.tasks.filter { $0.repeats == true }.map(\.title) == ["Preparar demo"])
    source.items["t4"]?.repeats = nil; wait { await organizer.refresh() }; round()
    let demo = fixture.taskID("t4")
    try phone.perform([.setDue(task: demo, from: SyncDue(day: next), to: SyncDue(day: day))])
    source.items["t4"]?.due = TaskDue(date: OrganizerFixture.day(hour(9), 5)); source.items["t4"]?.version = "fuera"
    wait { await organizer.refresh() }; round()
    try check("sync: a date changed elsewhere meanwhile stays, and the phone is told", organizer.tasks.item(id: demo)?.due?.date == OrganizerFixture.day(hour(9), 5) && phone.notices.first?.conflict == true)
    try phone.dismiss(phone.notices[0].id)
    source.offline = ["t5"]
    try phone.perform([.completeTask(id: fixture.taskID("t5"), done: true)]); round(); round()
    let units = organizer.tasks.units.filter { $0.writes.contains { $0.taskID == fixture.taskID("t5") } }.count
    try check("sync: without Todoist it waits, saying so, and is asked once", phone.pending.count == 1 && phone.waiting.values.first == "Todoist no responde" && units == 1)
    source.offline = []; wait { await organizer.refresh() }; round()
    try check("sync: and is done when it comes back", organizer.tasks.item(id: fixture.taskID("t5"))?.completed == true && phone.pending.isEmpty && phone.notices.isEmpty)

    // Reopened without Todoist, it is open here at once, and the order still waits: refused in the end, the phone is told why.
    source.offline = ["t5"]
    try phone.perform([.completeTask(id: fixture.taskID("t5"), done: false)]); round(); round(); round()
    try check("sync: reopened without Todoist it is open here, and the phone goes on waiting", organizer.tasks.item(id: fixture.taskID("t5"))?.completed == false && phone.pending.count == 1 && phone.waiting.values.first == "Todoist no responde")
    source.offline = []; source.rejected = ["t5"]; wait { await organizer.refresh() }; round()
    try check("sync: refused when it comes back, it is done again and the phone is told", organizer.tasks.item(id: fixture.taskID("t5"))?.completed == true && phone.pending.isEmpty && phone.notices.count == 1)
    try phone.dismiss(phone.notices[0].id); source.rejected = []
    try phone.perform([.completeTask(id: fixture.taskID("t5"), done: false)]); round()
    try check("sync: asked again, it is reopened there", source.items["t5"]?.completed == false && phone.pending.isEmpty && phone.notices.isEmpty)
    try phone.perform([.completeTask(id: fixture.taskID("t5"), done: true)]); round()

    // Two at once, and both opened again as they were said, not the other way round: neither leaves.
    let pair = ["t4", "t5"].map { fixture.taskID($0) }
    try phone.perform(pair.map { .completeTask(id: $0, done: false) }); round()
    source.offline = ["t4", "t5"]; let sent = source.writes.count
    try phone.perform(pair.map { .completeTask(id: $0, done: true) }); round()
    try phone.perform(pair.map { .completeTask(id: $0, done: false) }); round(); round()
    source.offline = []; wait { await organizer.refresh() }; round(); round()
    try check("sync: two done and opened again without Todoist change nothing there", ["t4", "t5"].allSatisfy { source.items[$0]?.completed == false } && phone.pending.isEmpty && phone.notices.isEmpty
        && !source.writes[sent...].contains { $0.change == .uncomplete })
    try phone.perform([.completeTask(id: fixture.taskID("t5"), done: true)]); round()

    // Done, taken back and done again before Todoist hears any of it: the last one stands.
    let fifth = fixture.taskID("t5"); try phone.perform([.completeTask(id: fifth, done: false)]); round(); source.down = true
    try phone.perform([.completeTask(id: fifth, done: true)]); round()
    // The first one left and nobody knows if it got there; then not even that can be asked, so it is still being taken back when the last one comes.
    source.gone = true; for done in [false, true] { try phone.perform([.completeTask(id: fifth, done: done)]); round() }
    round(); source.down = false; source.gone = false; for _ in 0..<3 { wait { await organizer.refresh() }; round() }
    try check("sync: done, undone and done again without Todoist ends done", source.items["t5"]?.completed == true && phone.pending.isEmpty && phone.notices.isEmpty)
    // Done on the Mac without Todoist; on the phone, done as well and taken back: open.
    for leaving in [true, false] {
        try phone.perform([.completeTask(id: fifth, done: false)]); round(); source.down = true
        organizer.complete(fifth)
        // While it is leaving, and once it is known to wait.
        if leaving { spin(timeout: 0.1) { false } } else { spin(timeout: 15) { organizer.tasks.units.contains { $0.status.isPending && $0.writes.contains { $0.taskID == fifth } } } }
        let both = try phone.perform([.completeTask(id: fifth, done: true)]); round(); try phone.perform([.completeTask(id: fifth, done: false)], undoes: both.id); round()
        source.down = false; for _ in 0..<3 { wait { await organizer.refresh() }; round() }
        try check("sync: done on the Mac without Todoist (\(leaving ? "leaving" : "waiting")), and taken back on the phone, ends open", source.items["t5"]?.completed == false && organizer.tasks.item(id: fifth)?.completed == false && phone.pending.isEmpty && phone.notices.isEmpty)
    }
    try phone.perform([.completeTask(id: fifth, done: true)]); round()

    // Without Todoist, what is said of a new task waits behind it: on the phone with its hour, and in the Mac's own field.
    func all(_ title: String) -> [TaskItem] { source.items.values.filter { $0.title == title } }
    source.down = true
    let dentist = SyncBlockTask(id: "phone-d", title: "Dentista")
    let dated = try phone.perform([.createTask(id: "phone-d", title: "Dentista", due: SyncDue(day: day), detail: SyncTaskDetail(priority: 1)), .createBlock(id: "phone-db", title: "Dentista", span: span(20, 21), tasks: [dentist])])
    round(); round()
    var mac: (OrganizerWriteResult, [OrganizerUndoStep], String)?, dropped: (OrganizerWriteResult, [OrganizerUndoStep], String)?
    wait { mac = await organizer.createTask(title: "Llamar al seguro", due: nil, origin: .todoist, minutes: nil, priority: 1).value; dropped = await organizer.createTask(title: "Otra", due: nil, origin: .todoist, minutes: nil, priority: 2).value }
    wait { await organizer.undoUnits(dropped!.1).value }
    try check("sync: without Todoist the block is made all the same and nothing is refused", service.events.filter { $0.title == "Dentista" }.count == 1 && phone.notices.isEmpty && mac?.0 == .waiting(on: "Todoist"))
    source.down = false; wait { await organizer.refresh() }; round(); wait { await organizer.refresh() }
    try check("sync: when it comes back each task is there once, with its priority; the one undone meanwhile is not",
        all("Dentista").map(\.priority) == [1] && all("Llamar al seguro").map(\.priority) == [1] && all("Otra").isEmpty && phone.outcome(of: dated.id) == .done && phone.notices.isEmpty)
    try phone.undo(dated.id); wait { await organizer.undoUnits(mac!.1).value }; round()
    try check("sync: and undoing takes each away whole", all("Dentista").isEmpty && all("Llamar al seguro").isEmpty && !service.events.contains { $0.title == "Dentista" })
    // Written down, deleted and brought back before Todoist had it: it is there once.
    source.down = true
    let vaiven = SyncOp.createTask(id: "vaiven", title: "Vaivén", due: nil)
    try phone.perform([vaiven]); round(); round()
    try phone.perform([.deleteTask(id: "vaiven", title: "Vaivén", due: nil)]); try phone.perform([vaiven]); round(); round()
    source.down = false; for _ in 0..<2 { wait { await organizer.refresh() }; round() }
    try check("sync: a task deleted before it left and brought back is not lost (\(all("Vaivén").count), \(phone.pending.count) waiting, \(phone.notices.map(\.reason)))", all("Vaivén").count == 1 && phone.pending.isEmpty && phone.notices.isEmpty)
    // Brought back when Todoist is there again but nobody has read it yet: once, not also the one that was being taken back.
    source.down = true
    let otra = SyncOp.createTask(id: "vaiven2", title: "Ida y vuelta", due: nil)
    try phone.perform([otra]); round(); round()
    try phone.perform([.deleteTask(id: "vaiven2", title: "Ida y vuelta", due: nil)]); round()
    source.down = false; try phone.perform([otra]); round(); for _ in 0..<2 { wait { await organizer.refresh() }; round() }
    try check("sync: brought back before Todoist is read again, it is there once (\(all("Ida y vuelta").count), \(phone.pending.count) waiting, \(phone.notices.map(\.reason)))", all("Ida y vuelta").count == 1 && phone.pending.isEmpty && phone.notices.isEmpty)
    // Put off and taken back to the day it had, already past.
    source.items["tarde"] = TaskItem(origin: .todoist, originID: "tarde", title: "Con retraso", due: TaskDue(date: "2026-01-02"), version: "v1"); wait { await organizer.refresh() }; round()
    let overdue = fixture.taskID("tarde"), was = SyncDue(day: "2026-01-02")
    try phone.perform([.setDue(task: overdue, from: was, to: SyncDue(day: day))]); round()
    let off = source.items["tarde"]?.due?.date
    try phone.perform([.setDue(task: overdue, from: SyncDue(day: day), to: was)]); round()
    try check("sync: a task put off goes back to its day, though it is past (\(phone.notices.map(\.reason)))", off == day && source.items["tarde"]?.due?.date == "2026-01-02" && phone.notices.isEmpty)
    source.items["tarde"] = nil; source.items = source.items.filter { !["Vaivén", "Ida y vuelta"].contains($0.value.title) }; wait { await organizer.refresh() }; round()
    // One that repeats is never read as done: the order knows it did it, and the date moves once.
    source.items["rep"] = TaskItem(origin: .todoist, originID: "rep", title: "Regar", due: TaskDue(date: day), version: "v1"); source.items["rep"]!.repeats = "every day"
    wait { await organizer.refresh() }; round()
    let water = fixture.taskID("rep"); source.offline = ["rep"]
    try phone.perform([.completeTask(id: water, done: true)]); round(); round()
    source.offline = []; wait { await organizer.refresh() }; round(); round()
    try check("sync: one that repeats, done with no connection, moves one date and nobody says it failed", source.items["rep"]?.due?.date == next
        && phone.pending.isEmpty && phone.notices.isEmpty)
    // Taken back once it is there: the date does not go back, and the phone is told instead of hearing that it did.
    try phone.perform([.completeTask(id: water, done: false)]); round()
    try check("sync: taking it back is refused with its reason", phone.notices.first?.reason.contains("se repite") == true && source.items["rep"]?.due?.date == next)
    if let told = phone.notices.first { try phone.dismiss(told.id) }
    let at = organizer.state.tasksDone[water]; organizer.followFinished()
    try check("sync: and its time of done stays, though it is open on its next date", at != nil && organizer.state.tasksDone[water] == at && organizer.tasks.wentOn(water) != nil)
    stand(at: 9.5); organizer.complete(water); _ = spin { source.items["rep"]?.due?.date != next }
    try check("sync: done again, its time is the new one", organizer.state.tasksDone[water].map { abs($0.timeIntervalSince(hour(9.5))) < 1 } == true); stand(at: 9)
    // Done once more with no network and taken back before it left: it is open as he wants, and nobody hears that it cannot be, for having been done before.
    stand(at: 9.6); let stood = source.items["rep"]?.due?.date; wait { await organizer.refresh() }; round(); source.down = true
    try phone.perform([.completeTask(id: water, done: true)]); round(); round()
    let onItsWay = organizer.tasks.moving.contains { $0.writes.contains { $0.taskID == water } }
    try phone.perform([.completeTask(id: water, done: false)]); round(); source.down = false; wait { await organizer.refresh() }; round()
    try phone.perform([.completeTask(id: water, done: false)]); round()
    try check("sync: done with no network and taken back, one done before keeps its date and nothing is refused (\(phone.notices.map(\.reason)))", onItsWay && source.items["rep"]?.due?.date == stood && phone.notices.isEmpty && phone.pending.isEmpty); stand(at: 9)
    source.items["rep"] = nil; wait { await organizer.refresh() }; round()

    // Blocks.
    let gym = SyncBlockTask(id: "phone-2", title: "Gimnasio")
    let block = try phone.perform([.createTask(id: "phone-2", title: "Gimnasio", due: nil), .createBlock(id: "phone-block", title: "Gimnasio", span: span(18, 19), tasks: [gym])]); round()
    func google(_ title: String) -> [CalendarEvent] { service.events.filter { $0.title == title } }
    try check("sync: a task with an hour is one block in Google that keeps the phone's id", google("Gimnasio").count == 1 && phone.picture.blocks.first { $0.id == "phone-block" }?.tasks == [gym]
        && !phone.picture.list(now: hour(9)).contains { $0.id == "phone-2" } && phone.picture == organizer.sync!.picture())
    try phone.perform([.changeBlock(id: "phone-block", from: span(18, 19), to: span(20, 21))]); round()
    try check("sync: moved", google("Gimnasio").first.flatMap { CalendarDates.parse($0.start) } == hour(20))
    // To another day with its task, and back. Todoist's engine takes no date already past, but one it moved goes back to where it was.
    func toAnotherDay() throws {
        let bill = fixture.taskID("t1"), held = source.items["t1"]!.due, yesterday = OrganizerFixture.day(hour(9), -1)
        func dated(_ due: TaskDue, _ from: Double) -> String {
            source.items["t1"]?.due = due; wait { await organizer.refresh() }
            let event = fixture.event("Con fecha", hour(from), hour(from + 1), url: OrganizerPlan.blockURL(taskID: bill)); service.events.append(event); organizer.render(); round()
            return event.eventID
        }
        func take(_ id: String, _ due: TaskDue, _ from: Double, _ to: Double) throws -> SyncOrder {
            try phone.perform([.changeBlock(id: id, from: span(from, from + 1), to: span(to, to + 1)),
                .setDue(task: bill, from: SyncDue(day: due.date, time: due.time), to: SyncDue(day: RoutineDays.key(hour(to), .current), time: due.time))])
        }
        func at(_ from: Double, _ due: TaskDue) -> Bool { google("Con fecha").first.flatMap { CalendarDates.parse($0.start) } == hour(from) && source.items["t1"]?.due == due }
        stand(at: 16.4)
        for (name, due, from, to) in [("yesterday's to today", TaskDue(date: yesterday), -14, 19), ("yesterday's with its hour still to come", TaskDue(date: yesterday, time: "23:00"), -14, 19),
                                      ("today's, its hour over, to tomorrow", TaskDue(date: day, time: "09:00"), 10, 34)] as [(String, TaskDue, Double, Double)] {
            let order = try take(dated(due, from), due, from, to); round()
            let went = at(to, TaskDue(date: RoutineDays.key(hour(to), .current), time: due.time)); try phone.undo(order.id); round()
            try check("sync: \(name), and back where it was (\(phone.notices.map(\.reason)))", went && at(from, due) && phone.notices.isEmpty && phone.pending.isEmpty)
            service.events.removeAll { $0.title == "Con fecha" }; organizer.render(); round()
        }
        // It arrives late: the task's hour went by on the way, and it goes with its block all the same.
        let due = TaskDue(date: yesterday, time: "17:30"), tardy = try take(dated(due, -14), due, -14, 19)
        stand(at: 18); round()
        let moved = at(19, TaskDue(date: day, time: "17:30")) && phone.notices.isEmpty; try phone.undo(tardy.id); round()
        try check("sync: late, the block moves with its task and nothing is refused; and back (\(phone.notices.map(\.reason)))", moved && at(-14, due) && phone.notices.isEmpty)
        service.events.removeAll { $0.title == "Con fecha" }; source.items["t1"]?.due = held; stand(at: 9); wait { await organizer.refresh() }; round()
    }
    try toAnotherDay()
    try phone.undo(phone.perform([.removeBlock(id: "phone-block", title: "Gimnasio", span: span(20, 21), tasks: [gym])]).id); round()
    try check("sync: removed and brought back, with its task", google("Gimnasio").count == 1 && phone.picture.blocks.first { $0.id == "phone-block" }?.tasks == [gym] && phone.notices.isEmpty)
    // Editing, from the phone.
    let rename = try phone.perform([.setTitle(task: "phone-2", from: "Gimnasio", to: "Gimnasio y sauna"), .setPriority(task: "phone-2", title: "Gimnasio", from: 4, to: 1)]); round()
    try check("sync: a task renamed and made urgent is so in its origin", source.items.values.contains { $0.title == "Gimnasio y sauna" && $0.priority == 1 } && phone.notices.isEmpty && phone.pending.isEmpty && phone.picture == organizer.sync!.picture())
    try phone.undo(rename.id); round()
    try check("sync: and as it was when undone", source.items.values.contains { $0.title == "Gimnasio" && $0.priority == 4 } && phone.notices.isEmpty)
    // Where a task stands, moved from the phone: what its origin can say goes to it, the rest stays here, and it all comes back.
    func stands() -> String? { phone.picture.tasks.first { $0.id == demo }?.bucket }
    let stoodAt = stands()!, started = try phone.perform([.placeTask(id: demo, title: "Preparar demo", from: stoodAt, to: "doing")]); round()
    try check("sync: put in «En curso» from the phone, it is so here (from \(stoodAt))", stands() == "doing" && organizer.state.placed[demo]?.kind == .doing && phone.notices.isEmpty && phone.picture == organizer.sync!.picture())
    try phone.undo(started.id); round()
    try check("sync: and back where it was", stands() == stoodAt && phone.notices.isEmpty)
    let labels = source.items["t4"]?.labels, parked = try phone.perform([.placeTask(id: demo, title: "Preparar demo", from: stoodAt, to: "someday")]); round()
    try check("sync: «Algún día» from the phone is so in its origin", source.items.values.first { $0.title == "Preparar demo" }?.labels.contains(TaskLabels.someday) == true && stands() == "someday")
    try phone.undo(parked.id); round()
    try check("sync: and out of it when undone (\(labels ?? []), \(phone.notices.map(\.reason)))", source.items.values.first { $0.title == "Preparar demo" }?.labels.contains(TaskLabels.someday) == false && stands() != "someday" && phone.notices.isEmpty && phone.picture == organizer.sync!.picture())
    let two = SyncBlockText(title: "Tarde", tasks: [gym, SyncBlockTask(id: demo, title: "Preparar demo")]), one = SyncBlockText(title: "Gimnasio", tasks: [gym])
    let edit = try phone.perform([.editBlock(id: "phone-block", at: hour(20), from: one, to: two)]); round()
    try check("sync: a block with a new name and a second task keeps its hours and its id", google("Tarde").count == 1 && google("Tarde").first.flatMap { CalendarDates.parse($0.start) } == hour(20)
        && phone.picture.blocks.first { $0.id == "phone-block" }?.tasks.map(\.id) == ["phone-2", demo] && phone.picture == organizer.sync!.picture())
    try phone.perform([.editBlock(id: "phone-block", at: hour(20), from: two, to: SyncBlockText(title: "Tarde", tasks: []))]); round()
    try check("sync: emptied, no task stays tied to it, and they are back in the list", phone.picture.blocks.first { $0.id == "phone-block" }?.tasks == [] && google("Tarde").count == 1
        && phone.picture.list(now: hour(9)).contains { $0.id == "phone-2" } && phone.notices.isEmpty)
    try phone.perform([.editBlock(id: "phone-block", at: hour(20), from: SyncBlockText(title: "Tarde", tasks: []), to: one)]); round()
    try check("sync: and back", edit.title == "Tarde" && google("Gimnasio").count == 1 && phone.picture.blocks.first { $0.id == "phone-block" }?.tasks == [gym])

    let payments = phone.picture.blocks.first { $0.title == "Conectar pagos" }!
    let gone = try phone.perform([.removeBlock(id: payments.id, title: payments.title, span: payments.span, tasks: [])]); round()
    let away = google("Conectar pagos").isEmpty
    try phone.undo(gone.id); round()
    try check("sync: a block brought back has the notes and colour the phone never saw", away && google("Conectar pagos").first?.notes == "SECRETO-propias" && google("Conectar pagos").first?.colorID == "3"
        && phone.picture.blocks.contains { $0.id == payments.id })
    service.rejectedCreates = ["Rechazado"]
    let bad = try phone.perform([.setDue(task: "phone-2", from: nil, to: SyncDue(day: day)), .createBlock(id: "no", title: "Rechazado", span: span(22, 23), tasks: [])]); round()
    try check("sync: Google refuses one of a batch: nothing of it stays and the phone has the reason", organizer.tasks.item(id: "phone-2")?.due == nil && google("Rechazado").isEmpty && phone.notices.first?.id == bad.id && phone.notices.first?.conflict == false)
    try phone.dismiss(bad.id)
    let read = phone.picture.reading(of: hour(9), calendar: .current)
    service.events[service.events.firstIndex { $0.title == "Daily" }!].end = CalendarDates.text(hour(10.25)); organizer.render()
    let stale = try phone.perform([.createBlock(id: "plan", title: "Plan", span: span(16, 17), tasks: [])], reading: [read]); round()
    try check("sync: a batch on a day that changed is refused", phone.outcome(of: stale.id) == .conflict("El día ha cambiado desde que se leyó") && google("Plan").isEmpty)
    try phone.dismiss(stale.id)

    // The log lost: the same orders come again.
    let shelf2 = MemorySyncTransport(), orders = [made, block]
    organizer.stopSync(); try FileManager.default.removeItem(at: fixture.directory.appendingPathComponent("sync"))
    wait { try? await shelf2.send([SyncParcel(id: block.id, data: SyncCoding.encode({ var order = orders[1]; order.number = 1; return order }()))]) }
    try organizer.startSync(["icloud": shelf2]); organizer.sync!.patience = 2
    wait { await organizer.sync!.desk.sync() }
    try check("sync: even without its log, an order applied before makes nothing twice", google("Gimnasio").count == 1 && source.items.values.filter { $0.title == "Gimnasio" }.count == 1 && organizer.sync!.desk.inboxCount == 0
        && organizer.sync!.picture().blocks.contains { $0.id == "phone-block" })
    organizer.stopSync(); try FileManager.default.removeItem(at: fixture.directory.appendingPathComponent("sync"))
    let shelf3 = MemorySyncTransport(), again = try SyncClient(transport: shelf3, queue: Slate(), photo: Slate(), now: { Date(timeIntervalSince1970: clock.now / 1000) })
    try organizer.startSync(["icloud": shelf3]); organizer.sync!.patience = 2
    func pass() { wait { await again.sync(); await organizer.sync!.desk.sync(); await again.sync(); await organizer.sync!.desk.sync() } }
    pass()

    // Sessions.
    func pay() -> SyncBlock { again.picture.blocks.first { $0.title == "Conectar pagos" }! }
    stand(at: 10); try again.perform([.startWork(block: pay().id, at: hour(10))]); pass()
    try check("sync: started on the phone, it runs on the Mac", organizer.openSession?.phase == "running" && again.picture.work?.block == pay().id && again.picture.work?.since == hour(10)
        && abs((again.picture.work?.remaining(at: hour(10)) ?? 0) - 7200) < 61)
    stand(at: 10.5); try again.perform([.pauseWork(block: pay().id, title: "Conectar pagos", since: hour(10), at: hour(10.5))]); pass()
    try check("sync: paused, with its half hour", organizer.openSession?.phase == "paused" && again.picture.work?.running == false && again.picture.work?.done == 1800)
    stand(at: 10.75); try again.perform([.startWork(block: pay().id, at: hour(10.75))]); pass()
    stand(at: 11); let end = try again.perform([.finishWork(block: pay().id, title: "Conectar pagos", since: hour(10.75), at: hour(11))]); pass()
    try check("sync: ended, 45 minutes once", organizer.openSession == nil && again.picture.work == nil && pay().finished && abs(pay().worked - 2700) <= 2 && fixture.runtime.sessions.records().count == 1)
    try again.undo(end.id); pass()
    try check("sync: undoing the end goes on with the same session", organizer.openSession?.phase == "running" && fixture.runtime.sessions.records().isEmpty && again.picture.work?.block == pay().id)
    stand(at: 11.1); try again.perform([.finishWork(block: pay().id, title: "Conectar pagos", since: again.picture.work?.since, at: hour(11.1))]); pass()

    // The Mac off from start to end.
    stand(at: 20); try again.perform([.startWork(block: "phone-block", at: hour(20))])
    stand(at: 20.5); try again.perform([.pauseWork(block: "phone-block", title: "Gimnasio", since: hour(20), at: hour(20.5))])
    stand(at: 20.6); try again.perform([.startWork(block: "phone-block", at: hour(20.6))])
    stand(at: 20.9); try again.perform([.finishWork(block: "phone-block", title: "Gimnasio", since: hour(20.6), at: hour(20.9))])
    stand(at: 22); pass()
    let late = again.picture.blocks.first { $0.id == "phone-block" }
    try check("sync: worked with the Mac off: 48 minutes recorded in their block when it comes back", organizer.openSession == nil && again.pending.isEmpty && again.notices.isEmpty && abs((late?.worked ?? 0) - 2880) <= 2 && late?.finished == true)
    stand(at: 22.2); let past = organizer.sync!.picture().blocks.first { $0.title == "Daily" }
    try check("sync: a meeting stays as it is", past?.finished == false && past?.own == false)

    // Begun on the Mac at 14:00 and, without news of it, on the iPhone from 14:03 to 14:33: thirty-three minutes, not sixty-three.
    func begunOnBoth() throws {
        try again.perform([.createBlock(id: "doble", title: "Doble", span: span(14, 15), tasks: [])]); stand(at: 14); pass()
        let known = Set(fixture.runtime.sessions.records().map(\.id)); organizer.startBlock(google("Doble")[0].eventID); let going = organizer.openSession != nil
        stand(at: 14.9)
        let twice = try again.perform([.changeBlock(id: "doble", from: span(14, 15), to: span(14.05, 15.05)), .startWork(block: "doble", at: hour(14.05)), .finishWork(block: "doble", title: "Doble", since: hour(14.05), at: hour(14.55))]); pass()
        let hours = fixture.runtime.sessions.records().filter { !known.contains($0.id) }.reduce(0) { $0 + $1.elapsedMs / 60000 }
        try check("sync: begun on both, its hours count once (\(hours) min)", going && organizer.openSession == nil && again.outcome(of: twice.id) == .done && abs(hours - 33) < 0.1 && abs((again.picture.blocks.first { $0.id == "doble" }?.worked ?? 0) - 1980) <= 2)
        stand(at: 22.2); pass()
    }
    try begunOnBoth()

    // Ended on the iPhone with no network at 14:30: the Mac goes on, and by 15:36 has made the two blocks behind leave it room. Nobody has moved them.
    func pushedAlone(_ name: String, paused: Bool = false, _ asked: (_ finish: SyncOp) -> [[SyncOp]], here: (_ behind: CalendarEvent, _ last: CalendarEvent) throws -> Void = { _, _ in }, _ ends: (_ behind: [Double], _ last: [Double]) -> Bool) throws {
        func hours(_ title: String) -> [Double] { google(title).compactMap { CalendarDates.parse($0.start) }.map { (($0.timeIntervalSince(hour(0)) / 3600) * 100).rounded() / 100 } }
        let known = Set(fixture.runtime.sessions.records().map(\.id)); stand(at: 13.9)
        for (id, title, at) in [("largo", "Largo", 14.0), ("detras", "Detrás", 15), ("ultimo", "Último", 16)] { try again.perform([.createBlock(id: id + name, title: title, span: span(at, at + 1), tasks: [])]) }
        pass(); stand(at: 14); organizer.render(); organizer.startBlock(google("Largo")[0].eventID)
        if paused { stand(at: 14.1); try fixture.runtime.commands.pause(); stand(at: 14.2); try fixture.runtime.commands.resume(); spin(timeout: 0.1) { false } }
        for time in [15.1, 15.4, 15.6] { stand(at: time); organizer.render(); organizer.followOvertime(); spin(timeout: 0.1) { false } }
        let moved = hours("Detrás") == [15.75] && hours("Último") == [16.75]
        try here(google("Detrás")[0], google("Último")[0]); organizer.render()
        let orders = try asked(.finishWork(block: "largo" + name, title: "Largo", since: hour(paused ? 14.2 : 14), at: hour(14.5))).map { try again.perform($0) }; pass(); spin(timeout: 0.1) { false }
        let behind = hours("Detrás"), last = hours("Último")
        try check("sync: left room by itself · \(name) (\(moved) \(behind) \(last) \(again.notices.map(\.reason)))", moved && orders.allSatisfy { again.outcome(of: $0.id) == .done } && again.notices.isEmpty && ends(behind, last))
        if organizer.openSession != nil { try fixture.runtime.commands.finish() }
        for record in fixture.runtime.sessions.records() where !known.contains(record.id) { _ = try fixture.runtime.history.delete(id: record.id) }
        spin(timeout: 0.1) { false }; service.events.removeAll { ["Largo", "Detrás", "Último", "Nuevo hueco"].contains($0.title) }; stand(at: 22.2); organizer.render(); pass()
    }
    let old = { (id: String) in SyncOp.removeBlock(id: id, title: "", span: span(15, 16), tasks: []) }
    try pushedAlone("vuelven a su hora", { [[$0]] }) { $0 == [15] && $1 == [16] }
    // A stretch after a pause is an event of its own, and it reached over the next one until this was known.
    try pushedAlone("con una pausa", paused: true, { [[$0]] }) { $0 == [15] && $1 == [16] }
    try pushedAlone("se quita antes de saberse", { [[old("detrasse quita antes de saberse")], [$0]] }) { $0.isEmpty && $1 == [16] }
    try pushedAlone("se mueve antes de saberse", { [[.changeBlock(id: "detrasse mueve antes de saberse", from: span(15, 16), to: span(18, 19))], [$0]] }) { $0 == [18] && $1 == [16] }
    // The hour he asks for is the one the Mac had given it: that one is his. The other cannot come back on top of it.
    try pushedAlone("a la misma hora", { [[.changeBlock(id: "detrasa la misma hora", from: span(15, 16), to: span(15.75, 16.75))], [$0]] }) { $0 == [15.75] && $1 == [16.75] }
    // Begun on the Mac where it was left, its hour is the one he began at: it stays, and nothing comes back on top of it.
    try pushedAlone("empezado en el Mac", { [[$0]] }, here: { behind, _ in stand(at: 15.8); try fixture.runtime.commands.finish(); organizer.render(); organizer.startBlock(behind.eventID); stand(at: 15.9) }) { $0 == [15.8] && $1 == [16.75] }
    // Moved by hand since: it stays, the other comes back.
    try pushedAlone("movido a mano", { [[$0]] }, here: { _, last in organizer.changeBlock(last.eventID, start: hour(19), end: hour(20)); spin(timeout: 0.1) { false } }) { $0 == [15] && $1 == [19] }
    // A meeting moved over them, and cancelled when it asks about its guests: nobody has chosen where they go.
    try pushedAlone("pregunta cancelada", { [[$0]] }, here: { behind, last in
        var meeting = fixture.event("Con Ana", hour(12), hour(13), guests: true); meeting.attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")]
        service.events.append(meeting); organizer.render()
        organizer.rearrange(PlannerRearrangement(block: .init(id: meeting.eventID, start: hour(15.75), end: hour(16.75)), pushed: [.init(id: behind.eventID, start: hour(16.75), end: hour(17.75)), .init(id: last.eventID, start: hour(17.75), end: hour(18.75))]))
        let asked = organizer.screen.planner.scopeDialog != nil; organizer.screen.planner.scopeDialog?.answer(.alertSecondButtonReturn)
        try check("sync: a meeting moved over blocks left aside asks first", asked && organizer.screen.planner.scopeDialog == nil)
        service.events.removeAll { $0.title == "Con Ana" }
    }) { $0 == [15] && $1 == [16] }
    // Something else is there by now: they stay.
    try pushedAlone("hueco ocupado", { [[$0]] }, here: { _, _ in try again.perform([.createBlock(id: "nuevo-hueco", title: "Nuevo hueco", span: span(15, 15.5), tasks: [])]); pass() }) { $0 == [15.75] && $1 == [16.75] }
    // He went on with it here: it was no mistake.
    try pushedAlone("siguió en el Mac", { [[$0]] }, here: { _, _ in try fixture.runtime.commands.pause(); organizer.stillHere(); try fixture.runtime.commands.resume() }) { $0 == [15.75] && $1 == [16.75] }

    // «Lo hice», and its undo.
    try again.perform([.createBlock(id: "hecho", title: "Repasar", span: span(8, 9), tasks: [])]); pass()
    let did = try again.perform([.logWork(block: "hecho", title: "Repasar", span: span(8, 9))]); pass()
    let logged = again.picture.blocks.first { $0.id == "hecho" }
    try again.undo(did.id); pass()
    let unlogged = again.picture.blocks.first { $0.id == "hecho" }
    try check("sync: «Lo hice» counts the block whole and can be taken back", logged?.worked == 3600 && logged?.finished == true && unlogged?.worked == 0 && unlogged?.finished == false)

    // The same undo as the iPhone sends it: a change of its own, that names no order.
    try again.perform([.logWork(block: "hecho", title: "Repasar", span: span(8, 9))]); pass()
    try again.perform([.unlogWork(block: "hecho", title: "Repasar", span: span(8, 9))]); pass()
    let gone8 = again.picture.blocks.first { $0.id == "hecho" }
    try check("sync: «Deshacer» of «Lo hice» on the iPhone takes the hour away", gone8?.worked == 0 && gone8?.finished == false)

    // The Mac asleep while the iPhone starts, pauses and goes on: the rest is not work, and past the hour of the block it still runs.
    try again.perform([.createBlock(id: "siesta", title: "Siesta", span: span(22.25, 22.75), tasks: [])]); pass()
    func nap() -> SyncBlock? { again.picture.blocks.first { $0.id == "siesta" } }
    stand(at: 22.25); try again.perform([.startWork(block: "siesta", at: hour(22.25))])
    stand(at: 22.35); try again.perform([.pauseWork(block: "siesta", title: "Siesta", since: hour(22.25), at: hour(22.35))])
    stand(at: 22.65); try again.perform([.startWork(block: "siesta", at: hour(22.65))])
    stand(at: 22.7); pass()
    try check("sync: a pause the Mac slept through is not counted as work", abs(Int(again.picture.work?.elapsed(at: hour(22.7)) ?? 0) - 540) <= 4 && again.picture.work?.running == true
        && abs((again.picture.work?.remaining(at: hour(22.7)) ?? 0) - 1260) <= 5)
    stand(at: 22.72); try again.perform([.finishWork(block: "siesta", title: "Siesta", since: again.picture.work?.since, at: hour(22.72))]); pass()
    try again.perform([.createBlock(id: "tarde", title: "Tarde", span: span(22.75, 23), tasks: [])]); pass()
    stand(at: 22.75); try again.perform([.startWork(block: "tarde", at: hour(22.75))])
    stand(at: 22.85); try again.perform([.pauseWork(block: "tarde", title: "Tarde", since: hour(22.75), at: hour(22.85))])
    stand(at: 23.1); try again.perform([.startWork(block: "tarde", at: hour(23.1))])
    stand(at: 23.15); pass()
    try check("sync: resumed past its hour with the Mac asleep, it goes on", again.notices.isEmpty && again.picture.work?.block == "tarde" && again.picture.work?.running == true && abs((again.picture.work?.elapsed(at: hour(23.15)) ?? 0) - 540) <= 4)
    stand(at: 23.2); try again.perform([.finishWork(block: "tarde", title: "Tarde", since: again.picture.work?.since, at: hour(23.2))]); pass()
    try check("sync: and its time is counted once", abs((again.picture.blocks.first { $0.id == "tarde" }?.worked ?? 0) - 720) <= 6)

    // Paused on the iPhone while the Mac, without network, went on counting; and then ended there.
    try again.perform([.createBlock(id: "sola", title: "Sola", span: span(23.25, 23.75), tasks: [])]); pass()
    stand(at: 23.25); try again.perform([.startWork(block: "sola", at: hour(23.25))]); pass()
    stand(at: 23.3); try again.perform([.pauseWork(block: "sola", title: "Sola", since: hour(23.25), at: hour(23.3))])
    stand(at: 23.5); pass()
    try check("sync: what the Mac counted after the iPhone's pause is taken away", again.picture.work?.block == "sola" && again.picture.work?.running == false && abs((again.picture.work?.done ?? 0) - 180) <= 4)
    stand(at: 23.55); try again.perform([.startWork(block: "sola", at: hour(23.55))]); pass()
    stand(at: 23.6); try again.perform([.pauseWork(block: "sola", title: "Sola", since: hour(23.55), at: hour(23.6))])
    stand(at: 24.5); fixture.app.shell.refresh(); try fixture.runtime.commands.tick(); pass()
    let ledger = fixture.runtime.sessions.records() + (fixture.runtime.sessions.snapshot().active.map { [$0] } ?? [])
    let sola = ledger.filter { $0.objective == "Sola" }.reduce(0.0) { $0 + $1.elapsedMs / 1000 }
    try check("sync: also when it reached the end by itself", again.picture.work?.running != true && abs(sola - 360) <= 6)
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    // Hours of one block written down in several goes: the first ones are in the block, the others in events of their own, and none is left at odds with Google.
    spin(timeout: 5) { organizer.runtime.calendar.syncConflicts.isEmpty && !service.events.isEmpty }
    let odds = organizer.runtime.calendar.syncConflicts.map { "\($0.sessionID.suffix(12)): \($0.message)" }
    let marks = service.events.map(\.url).filter { $0.hasPrefix("deepwork://session/") }
    try check("sync: hours of a block that already has others do not stay in conflict with the calendar, nor are written twice (\(odds))", odds.isEmpty && Set(marks).count == marks.count)
    // Of a start and its end, the end comes hours later.
    stand(at: 24.75); try again.perform([.createBlock(id: "coja", title: "Coja", span: span(24.75, 25.75), tasks: [])]); pass()
    try again.perform([.startWork(block: "coja", at: hour(24.75))])
    stand(at: 28); pass()
    try again.perform([.finishWork(block: "coja", title: "Coja", since: hour(24.75), at: hour(25))]); pass()
    try check("sync: a start whose end comes later is worked only until its end", again.picture.blocks.first { $0.id == "coja" }.map { abs($0.worked - 900) <= 3 && $0.finished } == true)
    // Of what is taken away nothing is left to settle with Google; other checks above left theirs.
    func unsettled() -> Set<String> { Set(organizer.runtime.calendar.syncConflicts.map { "\($0.sessionID) \($0.message)" }) }
    let settledBefore = unsettled()
    // The start itself came when it had already ended: the session that begins here is of nobody.
    stand(at: 29); try again.perform([.createBlock(id: "tardia", title: "Tardía", span: span(29, 31), tasks: [])]); pass()
    try again.perform([.startWork(block: "tardia", at: hour(29))]); stand(at: 29.35); pass()
    stand(at: 30); try again.perform([.finishWork(block: "tardia", title: "Tardía", since: hour(29), at: hour(29.2))]); pass()
    let tardy = again.picture.blocks.first { $0.id == "tardia" }
    try check("sync: also when the start comes after the end (\(tardy?.worked ?? -1) s)", tardy.map { abs($0.worked - 720) <= 3 && $0.finished } == true && organizer.openSession == nil)
    let length = service.events.first { $0.title == "Tardía" }.flatMap { event in CalendarDates.parse(event.start).flatMap { from in CalendarDates.parse(event.end).map { $0.timeIntervalSince(from) } } } ?? 0
    try check("sync: and its block in Google is not left at the hour the Mac heard of it (\(Int(length)) s, \(unsettled().subtracting(settledBefore)))", length >= 700 && unsettled().subtracting(settledBefore).isEmpty)
    // A session past its time that may be what he is doing, and «Lo hice» in another block: it is not touched, and he is told whose the hours are.
    stand(at: 31); try again.perform([.createBlock(id: "larga", title: "Larga", span: span(31, 31.5), tasks: []), .createBlock(id: "otra", title: "Otra", span: span(32, 33), tasks: []), .createBlock(id: "roza", title: "Roza", span: span(31.25, 31.75), tasks: [])]); pass()
    try again.perform([.startWork(block: "larga", at: hour(31))]); pass()
    func hours(_ id: String) -> Int { again.picture.blocks.first { $0.id == id }?.worked ?? -1 }
    stand(at: 34); let tooSoon = try again.perform([.logWork(block: "otra", title: "Otra", span: span(32, 33))]); pass()
    let whose = again.notices.first?.reason; if let told = again.notices.first { try again.dismiss(told.id) }
    try again.perform([.unlogWork(block: "otra", title: "Otra", span: span(32, 33))]); pass()
    let going = organizer.openSession.map { OrganizerPlan.worked($0, start: hour(31), end: hour(34), now: hour(34)).reduce(0) { $0 + $1.duration } } ?? 0
    try check("sync: «Lo hice» takes nothing from a session going on, nor does its undo (\(Int(going)) s, \(whose ?? "-"))", again.outcome(of: tooSoon.id) != .done && whose == "Esas horas ya están contadas en «Larga»"
        && organizer.openSession?.phase == "running" && abs(going - 10800) <= 3 && hours("otra") == 0)
    // From an iPhone not updated yet, with its task done in the same order: the task stays done, and it is said here.
    let mark = SyncOp.createTask(id: "marcada", title: "Marcada", due: nil); try again.perform([mark]); pass()
    try again.perform([.completeTask(id: "marcada", done: true), .logWork(block: "otra", title: "Otra", span: span(32, 33))]); pass()
    try check("sync: hours somebody else has do not open the task done with them (\(barNotice(fixture)))", source.items.values.first { $0.title == "Marcada" }?.completed == true && again.notices.isEmpty && hours("otra") == 0
        && barNotice(fixture) == "Las horas de «Otra» no se han apuntado: ya están contadas en «Larga».")
    // Of the very block going on, there is nothing to write down nor to refuse.
    try again.perform([.logWork(block: "larga", title: "Larga", span: span(31, 31.5))]); pass()
    try check("sync: nor from its own block", organizer.openSession?.phase == "running" && again.notices.isEmpty)
    // Its end known, those hours are free.
    try again.perform([.finishWork(block: "larga", title: "Larga", since: hour(31), at: hour(31.5))]); pass()
    try again.perform([.logWork(block: "otra", title: "Otra", span: span(32, 33))]); pass()
    try check("sync: once that one ends, «Lo hice» has its hours (\(hours("larga")), \(hours("otra")))", abs(hours("larga") - 1800) <= 3 && hours("otra") == 3600 && again.notices.isEmpty)
    try again.perform([.logWork(block: "roza", title: "Roza", span: span(31.25, 31.75))]); pass()
    try check("sync: of hours half taken, the free ones, and it is said (\(hours("roza")), \(barNotice(fixture)))", abs(hours("roza") - 900) <= 3 && again.notices.isEmpty && barNotice(fixture).contains("ya está contado en «Larga»"))
    // One begun on the Mac without a block and ended on the iPhone: its hours are its own, and nothing is said.
    try fixture.runtime.commands.start(objective: "Suelta"); organizer.sessionChanged(); pass()
    let loose = again.picture.work?.block ?? "-"; stand(at: 34.5); fixture.app.shell.notify("")
    try again.perform([.finishWork(block: loose, title: "Suelta", since: hour(34), at: hour(34.5))]); pass()
    try check("sync: ending a session without a block says nothing of its hours (\(loose.prefix(8)), \(barNotice(fixture)))", loose.hasPrefix("session:") && organizer.openSession == nil && again.notices.isEmpty && !barNotice(fixture).contains("contadas"))
    // Asked for hours that another one does have: he is told.
    try again.perform([.createBlock(id: "encima", title: "Encima", span: span(32.25, 32.75), tasks: [])]); pass()
    try again.perform([.logWork(block: "encima", title: "Encima", span: span(32.25, 32.75))]); pass()
    try check("sync: hours already counted are not taken in silence", again.notices.first?.reason == "Esas horas ya están contadas en «Otra»")
    if let told = again.notices.first { try again.dismiss(told.id) }
    // A pause told after the Mac had heard late of its start: what it counted goes, and the block is still paused.
    stand(at: 35); try again.perform([.createBlock(id: "pausada", title: "Pausada", span: span(35, 36), tasks: [])]); pass()
    try again.perform([.startWork(block: "pausada", at: hour(35))]); stand(at: 35.4); pass()
    stand(at: 35.7); try again.perform([.pauseWork(block: "pausada", title: "Pausada", since: hour(35), at: hour(35.3))]); pass()
    try check("sync: a late pause leaves the block paused with its minutes (\(hours("pausada")) s, \(organizer.openSession?.phase ?? "-"))", abs(hours("pausada") - 1080) <= 4 && again.picture.work?.block == "pausada" && again.picture.work?.running == false && unsettled().subtracting(settledBefore).isEmpty)
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    // Ended on the iPhone with no network, and gone on with on the Mac: what he did here says that he was still at it.
    func ended(_ id: String, _ title: String, from: Double, to: Double, _ here: (Double, () throws -> Void), until: Double, end: Bool = true) throws {
        stand(at: from); try again.perform([.createBlock(id: id, title: title, span: span(from, from + 2), tasks: [])]); pass()
        try again.perform([.startWork(block: id, at: hour(from))]); pass()
        try again.perform([end ? .finishWork(block: id, title: title, since: hour(from), at: hour(to)) : .pauseWork(block: id, title: title, since: hour(from), at: hour(to))])
        stand(at: here.0); try here.1(); stand(at: until); pass(); pass()
    }
    func here() -> Int { let at = organizer.now(); return Int(organizer.openSession.map { OrganizerPlan.worked($0, start: at, end: at, now: at).reduce(0) { $0 + $1.duration } } ?? -1) }
    try ended("ambos", "Ambos", from: 36, to: 36.5, (36.8, { organizer.extendRunningBlock() }), until: 37)
    try check("sync: ended on the iPhone and gone on with on the Mac, its time is kept and it is seen going on (\(here()) s)", abs(here() - 3600) <= 4 && again.picture.work?.block == "ambos"
        && again.picture.work?.running == true && again.pending.isEmpty && again.notices.isEmpty)
    try fixture.runtime.commands.finish()
    try ended("cierre", "Cierre", from: 39, to: 39.5, (40, { organizer.finishOpen() }), until: 40.1)
    try check("sync: only closed on the Mac later, it ends when he said on the iPhone, and that is told (\(hours("cierre")) s, \(barNotice(fixture)))", abs(hours("cierre") - 1800) <= 4 && barNotice(fixture).contains("como en el iPhone"))
    try ended("roce", "Roce", from: 42, to: 42.5, (42.52, { organizer.stillHere() }), until: 43)
    try check("sync: something done here almost when it ended there changes nothing (\(hours("roce")) s)", abs(hours("roce") - 1800) <= 4 && organizer.openSession == nil)
    // The usual way: by then he is at another thing on the Mac. The first one ends when he said, and the other goes on.
    try ended("antes", "Antes", from: 48, to: 48.5, (49, { organizer.finishOpen(); try fixture.runtime.commands.start(objective: "Otra cosa") }), until: 49.2)
    try check("sync: with another session going on by then, the one ended on the iPhone ends there all the same (\(hours("antes")) s, \(organizer.openSession?.objective ?? "-"))", abs(hours("antes") - 1800) <= 4
        && organizer.openSession?.objective == "Otra cosa" && organizer.openSession?.phase == "running" && abs(here() - 720) <= 4)
    try fixture.runtime.commands.finish()
    // Begun and ended there with this Mac knowing nothing, and begun again here seconds before all of it arrives: the one of here is his.
    stand(at: 51); try again.perform([.createBlock(id: "luego", title: "Luego", span: span(51, 53), tasks: [])]); pass()
    try again.perform([.startWork(block: "luego", at: hour(51))]); try again.perform([.finishWork(block: "luego", title: "Luego", since: hour(51), at: hour(51.5))])
    stand(at: 51.9); organizer.anchor = hour(51); organizer.render()
    if let block = organizer.knownEvents.first(where: { $0.title == "Luego" }) { organizer.startBlock(block, focus: nil) }
    let begunHere = organizer.openSession?.phase == "running"; stand(at: 51.9 + 20.0 / 3600); pass(); stand(at: 52.2); pass(); pass()
    try check("sync: begun again here after ending it there, it goes on, and both hours count (\(here()) s, \(hours("luego")) s)", begunHere && organizer.openSession?.phase == "running" && abs(here() - 1080) <= 4
        && again.pending.isEmpty && again.notices.isEmpty && abs((again.picture.work?.done ?? 0) - 1800) <= 4)
    try fixture.runtime.commands.finish()
    // Only paused here after that: it may be to stop what he had ended there.
    try ended("parado", "Parado", from: 54, to: 54.5, (55, { try fixture.runtime.commands.pause() }), until: 55.2)
    try check("sync: only paused here later, it ends when he said on the iPhone (\(hours("parado")) s)", abs(hours("parado") - 1800) <= 4 && organizer.openSession == nil)
    try ended("dormido", "Dormido", from: 45, to: 45.3, (46, { try fixture.runtime.commands.pause() }), until: 46.2, end: false)
    try check("sync: paused by the Mac itself, a late pause of the iPhone takes away what was of more (\(hours("dormido")) s)", abs(hours("dormido") - 1080) <= 4 && again.picture.work?.running == false)
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    // With guests, he touches the block under way and says no to the question: nothing moves nor is written, and he was at it.
    var visit = fixture.event("Visita", hour(57), hour(59), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4")), guests: true)
    visit.attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")]
    stand(at: 57); service.told = []; service.events.append(visit); organizer.anchor = hour(57); organizer.render(); pass()
    let seen = again.picture.blocks.first { $0.title == "Visita" }!, planner = organizer.screen.planner
    func hand() -> Date? {
        let memory = try? SyncCoding.decode(OrganizerSync.Memory.self, Data(contentsOf: fixture.directory.appendingPathComponent("sync/blocks.json")))
        return organizer.openSession.flatMap { memory?.hand?[$0.id] }
    }
    func atIt() -> Bool { hand().map { abs($0.timeIntervalSince(organizer.now())) < 1 } == true }
    try again.perform([.startWork(block: seen.id, at: hour(57))]); pass()
    stand(at: 57.1); try again.perform([.changeBlock(id: seen.id, from: seen.span, to: span(57, 59.25))]); pass()
    try check("sync: what the iPhone asks for is not him in front of the Mac", organizer.openSession?.phase == "running" && hand() == nil)
    let quiet = organizer.openSession.map { organizer.secondsLeft($0) + organizer.now().timeIntervalSince(hour(57)) } ?? 0
    func same() -> Bool { google("Visita").map(\.start) == [visit.start] && google("Visita").map(\.end) == [visit.end] && service.told.isEmpty
        && organizer.openSession.map { abs(organizer.secondsLeft($0) + organizer.now().timeIntervalSince(hour(57)) - quiet) < 2 } == true }
    let moves: [(String, () -> Void)] = [("pushing the day", { organizer.rearrange(PlannerRearrangement(block: .init(id: visit.eventID, start: hour(57), end: hour(59.5)))) }),
                                         ("alone", { organizer.changeBlock(visit.eventID, start: hour(57), end: hour(59.5)) })]
    for (index, (name, move)) in moves.enumerated() {
        stand(at: 57.2 + Double(index) / 10); let before = atIt(); move()
        let asked = planner.scopeDialog != nil, noted = atIt()
        planner.scopeDialog?.answer(.alertSecondButtonReturn); pass()
        try check("sync: the block under way moved \(name) and cancelled: he is still at it, and nothing changes (\(asked), \(noted), \(same()))", !before && asked && noted && planner.scopeDialog == nil && same())
    }
    stand(at: 57.4); organizer.changeBlock(visit.eventID, start: hour(57), end: hour(59.5)); planner.scopeDialog?.answer(.alertFirstButtonReturn); pass()
    let moved = google("Visita").first.flatMap { CalendarDates.parse($0.end) } == hour(59.5) && service.told.count == 1
    stand(at: 57.5); let untouched = !atIt(); organizer.shell?.undoLast(); let undoing = atIt()
    planner.scopeDialog?.answer(.alertSecondButtonReturn)
    try check("sync: so is taking it back, also cancelled", moved && untouched && undoing && google("Visita").first.flatMap { CalendarDates.parse($0.end) } == hour(59.5) && service.told.count == 1)
    stand(at: 57.55); let still = !atIt(); organizer.recolorBlock(visit.eventID, "5")
    try check("sync: and giving it another colour", still && atIt() && google("Visita").first?.colorID == "5" && service.told.count == 1)
    // And his end of before on the iPhone, that comes now, does not stop it.
    try again.perform([.finishWork(block: seen.id, title: "Visita", since: hour(57), at: hour(57.1))]); stand(at: 57.6); pass(); pass()
    try check("sync: and an end of before on the iPhone does not stop it (\(here()) s)", organizer.openSession?.phase == "running" && abs(here() - 2160) <= 4 && again.pending.isEmpty)
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    service.events.removeAll { $0.title == "Visita" }; service.told = []; organizer.render(); pass()
    stand(at: 23.9)

    // Deleted on the iPhone and undone there: the whole task again, not only what the iPhone knew of it.
    source.items["t2"]?.notes = "Con sus notas"; source.items["t2"]?.labels = ["casa"]; wait { await organizer.refresh() }; pass()
    let budget = again.picture.tasks.first { $0.title == "Revisar presupuesto" }!
    try again.perform([.deleteTask(id: budget.id, title: budget.title, due: budget.due)]); pass()
    try again.perform([.createTask(id: budget.id, title: budget.title, due: budget.due, detail: SyncTaskDetail(priority: budget.priority))]); pass()
    let restored = source.items.values.filter { $0.title == "Revisar presupuesto" }
    try check("sync: a task deleted on the iPhone and brought back has its notes and labels", restored.count == 1 && restored[0].notes == "Con sus notas" && restored[0].labels == ["casa"] && organizer.tasks.item(id: budget.id) != nil && again.notices.isEmpty)
    let own = try again.perform([.createTask(id: "ida", title: "Ida y vuelta", due: nil)]); pass()
    try again.perform([.deleteTask(id: "ida", title: "Ida y vuelta", due: nil)]); pass()
    try again.perform([.createTask(id: "ida", title: "Ida y vuelta", due: nil)]); pass()
    try check("sync: also one made there", own.title == "Ida y vuelta" && source.items.values.filter { $0.title == "Ida y vuelta" }.count == 1 && organizer.tasks.item(id: "ida") != nil && again.notices.isEmpty)
    stand(at: 22.2)

    // Reminders.
    let memos = TaskSourceFake(origin: .reminders, key: "reminders", items: [])
    organizer.services.sources.append(memos); organizer.services.destinations.append(DesktopOrganizer.remindersDestination)
    organizer.tasks.replace(TaskSyncEngine(store: organizer.tasks.store, sources: organizer.services.sources, now: organizer.now, calendar: organizer.calendar, sleep: shortPause))
    let birthday = SyncReminder(id: "cumple", title: "Cumpleaños de Marta", due: SyncDue(day: OrganizerFixture.day(hour(9), 3)), yearly: true)
    let kept = try again.perform([.addReminder(birthday)]); pass()
    let shown = again.picture.reminders.contains(birthday), listed = again.picture.tasks.contains { $0.id == "cumple" }, yearly = memos.items.values.first?.repeats
    try again.undo(kept.id); pass()
    try check("sync: a birthday is a yearly reminder, apart from the list, and can be taken back", shown && !listed && yearly == TaskRepeat.yearly && memos.items.isEmpty && again.notices.isEmpty)

    // One that comes back: asked of its list where it can; elsewhere made once, with how often in its name.
    for back in [true, false] {
        source.comesBack = back; let id = "basura-\(back)"
        let made = try again.perform([.createTask(id: id, title: "Sacar la basura", due: SyncDue(day: OrganizerFixture.day(hour(9), 2)), detail: SyncTaskDetail(repeats: "FREQ=WEEKLY;BYDAY=MO"))]); pass()
        let asked = source.writes.compactMap { write -> String? in if case let .create(title, _, _, _, _, _, repeats) = write.change, title.hasPrefix("Sacar") { title + " " + (repeats ?? "una vez") } else { nil } }.last
        try check("sync: one that comes back, \(back ? "where it can" : "where it cannot") (\(asked ?? "-"))", asked == (back ? "Sacar la basura FREQ=WEEKLY;BYDAY=MO" : "Sacar la basura (cada lunes) una vez") && organizer.tasks.item(id: id) != nil && again.notices.isEmpty)
        try again.undo(made.id); pass(); try check("sync: …and «Deshacer» takes it back, whatever its name says", organizer.tasks.item(id: id) == nil && again.notices.isEmpty)
    }; source.comesBack = false
    // What he answers to those is kept here for a phone that begins again.
    try again.perform([.note(key: "reyes", value: "si")]); pass(); try again.perform([.note(key: "reyes", value: "nunca")]); pass()
    try check("sync: an answer is kept, the last one", again.picture.answers == ["reyes": "nunca"] && again.notices.isEmpty)
    try check("sync: the phone is told that this Mac makes the ones that come back", again.picture.repeats == true)

    // Weeks before they are shown, for the notices that come in time; from what is kept here, and no further.
    // By days, not hours: this one is the eve of the clocks going back.
    func on(_ days: Int) -> Date { organizer.calendar.date(byAdding: .day, value: days, to: fixture.today)! }
    var trip = fixture.event("Viaje a Lisboa", on(40), on(43)), remote = fixture.event("Muy lejos", on(90), on(91), foreign: true); trip.allDay = true; remote.allDay = true; service.events += [trip, remote]
    let distant = try again.perform([.addReminder(SyncReminder(id: "lejos", title: "Cumpleaños de Luis", due: SyncDue(day: OrganizerFixture.day(hour(9), 45)), yearly: true))]); stand(at: 23.4); organizer.render(); pass()
    let ahead = again.picture.further ?? [], near = again.picture.reminders.map(\.title)
    try check("sync: what is weeks ahead goes too, apart, and only what is dated (\(ahead.map { $0.title + " " + $0.due.day + ($0.yearly ? " anual" : "") }), cerca \(near), se espera \(OrganizerFixture.day(hour(9), 40)))", Set(ahead.map(\.title)) == ["Viaje a Lisboa", "Cumpleaños de Luis"] && !near.contains("Viaje a Lisboa") && !near.contains("Cumpleaños de Luis")
        && ahead.first { $0.title == "Viaje a Lisboa" }?.due.day == OrganizerFixture.day(hour(9), 40) && ahead.first { $0.title == "Cumpleaños de Luis" }?.yearly == true)
    try again.undo(distant.id); service.events.removeAll { ["Viaje a Lisboa", "Muy lejos"].contains($0.title) }; stand(at: 22.2); organizer.render(); pass()

    // Somebody is invited: Google would write to them. An older iPhone does not know, so the Mac gives it as an event and refuses the order.
    var invited = fixture.event("Con Ana", hour(34), hour(35), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4")), guests: true)
    invited.attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")]
    service.events.append(invited); organizer.render(); pass()
    let held = again.picture.blocks.first { $0.title == "Con Ana" }!
    let shove = try again.perform([.changeBlock(id: held.id, from: held.span, to: span(35, 36))]); pass()
    try check("sync: a block with guests is never moved from the iPhone", !held.own && !held.movable && again.outcome(of: shove.id)?.reason != nil && google("Con Ana").first.flatMap { CalendarDates.parse($0.start) } == hour(34) && service.told.isEmpty)
    try again.dismiss(shove.id)
    try check("sync: its task is in the iPhone's list, not hidden with it", again.picture.tasks.first { $0.id == fixture.taskID("t4") }?.later == false)
    // Begun late on the iPhone, with pauses the Mac slept through: the timer follows, its hours in Google do not.
    stand(at: 34.5)
    try again.perform([.startWork(block: held.id, at: hour(34))]); pass()
    let begun = organizer.openSession != nil
    try again.perform([.pauseWork(block: held.id, title: "Con Ana", since: hour(34), at: hour(34.25)), .startWork(block: held.id, at: hour(34.5))]); pass()
    try check("sync: working in it from the iPhone writes nothing its guests would get", begun && service.told.isEmpty && google("Con Ana").first.flatMap { CalendarDates.parse($0.end) } == hour(35))
    let left = organizer.openSession.map { organizer.secondsLeft($0) } ?? 0
    for _ in 0..<2 { try again.perform([.changeBlock(id: held.id, from: held.span, to: span(34, 35.25))]); pass() }
    let taken = try again.perform([.removeBlock(id: held.id, title: "Con Ana", span: held.span, tasks: [])]); pass()
    try check("sync: «+15 min» twice from the iPhone are thirty of the timer, and it cannot take the event away", left > 0 && organizer.openSession.map { organizer.secondsLeft($0) } == left + 1800
        && again.outcome(of: taken.id)?.reason != nil && google("Con Ana").count == 1 && service.told.isEmpty)
    try again.dismiss(taken.id)
    // The same order again, after a cut or a retry; and «Seguir» beside a meeting, that asks for less.
    let repeated = SyncStep(op: .changeBlock(id: held.id, from: held.span, to: span(34, 35.25)), id: "corte/0", ended: false), less = SyncStep(op: .changeBlock(id: held.id, from: held.span, to: span(34, 34.75)), id: "seguir/0", ended: false, resumes: true)
    var answers: [SyncResult] = []
    wait { for step in [repeated, repeated, less] { answers.append(await organizer.sync!.perform(step)) } }
    let once = organizer.openSession.map { organizer.secondsLeft($0) } == left + 2700
    let written = try SyncCoding.decode(OrganizerSync.Memory.self, Data(contentsOf: fixture.directory.appendingPathComponent("sync/blocks.json"))).grown?["corte/0"] != nil
    let older = try SyncCoding.decode(OrganizerSync.Memory.self, Data(#"{"names":{},"kept":{}}"#.utf8))
    try check("sync: an order that comes twice adds its minutes once, also over a restart, and a file from before opens", answers == [.done, .done, .done] && once && written && older.grown == nil)
    // «Deshacer» of «+15 min»: by its order, or as the opposite change, over the hours the iPhone had left or over the Mac's.
    func counts(_ more: Double) -> Bool { organizer.openSession.map { abs(organizer.secondsLeft($0) - left - more) < 1 } == true }
    let quarter = try again.perform([.changeBlock(id: held.id, from: held.span, to: span(34, 35.25))]); pass()
    let atFour = counts(3600), first = try again.undo(quarter.id); pass()
    let atThree = counts(2700), second = try again.perform([.changeBlock(id: held.id, from: span(34, 35.25), to: held.span)]); pass()
    let atTwo = counts(1800), third = try again.perform([.changeBlock(id: held.id, from: held.span, to: span(34, 34.75))]); pass()
    try check("sync: «Deshacer» of «+15 min» on a block with guests takes the quarter off the timer (\([atFour, atThree, atTwo, counts(900)]))", atFour && atThree && atTwo && counts(900)
        && [first, second, third].allSatisfy { again.outcome(of: $0.id) == .done } && google("Con Ana").first.flatMap { CalendarDates.parse($0.end) } == hour(35) && service.told.isEmpty)
    let last = SyncStep(op: .changeBlock(id: held.id, from: span(34, 35.25), to: held.span), id: "vuelta/0", ended: false)
    var backs: [SyncResult] = []
    wait { for _ in 0..<2 { backs.append(await organizer.sync!.perform(last)) } }
    let none = counts(0), beyond = try again.perform([.changeBlock(id: held.id, from: held.span, to: span(34, 34.75))]); pass()
    try check("sync: once, also if it comes twice; and nothing that was not lent", backs == [.done, .done] && none && counts(0) && again.outcome(of: beyond.id)?.reason == "Tiene invitados: cámbialo en el Mac")
    try again.dismiss(beyond.id)
    organizer.finishOpen(); stand(at: 22.2)
    service.events.removeAll { $0.title == "Con Ana" }; organizer.render(); pass()

    // Stretched with its hours in Google, and somebody invited afterwards: they cannot go back without writing to her, and it is said.
    service.events.append(fixture.event("Con Luis", hour(34), hour(35), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4")))); organizer.render(); pass()
    let mine = again.picture.blocks.first { $0.title == "Con Luis" }!
    stand(at: 34.5); try again.perform([.startWork(block: mine.id, at: hour(34.5))]); pass()
    let grew = try again.perform([.changeBlock(id: mine.id, from: mine.span, to: span(34, 35.25))]); pass()
    let longer = again.outcome(of: grew.id) == .done && google("Con Luis").first.flatMap { CalendarDates.parse($0.end) } == hour(35.25), remains = organizer.openSession.map { organizer.secondsLeft($0) }
    let guest = service.events.firstIndex { $0.title == "Con Luis" }!
    service.events[guest].hasOtherAttendees = true; service.events[guest].attendees = [CalendarAttendee(email: "luis@example.com", name: "Luis")]; organizer.render(); pass()
    let byOrder = try again.undo(grew.id); pass()
    let opposite = try again.perform([.changeBlock(id: mine.id, from: span(34, 35.25), to: mine.span)]); pass()
    try check("sync: invited after a stretch, its «Deshacer» says it cannot, and nothing changes (\(again.outcome(of: byOrder.id)?.reason ?? "-"))", longer
        && [byOrder, opposite].allSatisfy { again.outcome(of: $0.id)?.reason == "Tiene invitados: cámbialo en el Mac" }
        && google("Con Luis").first.flatMap { CalendarDates.parse($0.end) } == hour(35.25) && remains != nil && organizer.openSession.map { organizer.secondsLeft($0) } == remains && service.told.isEmpty)
    try again.dismiss(byOrder.id); try again.dismiss(opposite.id)
    organizer.finishOpen(); stand(at: 22.2)
    service.events.removeAll { $0.title == "Con Luis" }; organizer.render(); pass()
    // Lent to the timer, and nobody is in the block by the time he takes it back: it goes back from the timer alone, and its hours were never others.
    service.events.append(fixture.event("Con Marta", hour(34), hour(35), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4")), guests: true))
    func marta(_ comes: Bool) {
        let place = service.events.firstIndex { $0.title == "Con Marta" }!
        service.events[place].hasOtherAttendees = comes; service.events[place].attendees = comes ? [CalendarAttendee(email: "marta@example.com", name: "Marta")] : []; organizer.render(); pass()
    }
    marta(true); let hers = again.picture.blocks.first { $0.title == "Con Marta" }!
    stand(at: 34.5); try again.perform([.startWork(block: hers.id, at: hour(34.5))]); pass()
    let atFirst = organizer.openSession.map { organizer.secondsLeft($0) } ?? 0
    func lentTo(_ more: Double) -> Bool { organizer.openSession.map { abs(organizer.secondsLeft($0) - atFirst - more) < 1 } == true }
    for (name, from, to) in [("the hours it had left", span(34, 35.25), hers.span), ("the Mac's", hers.span, span(34, 34.75))] {
        marta(true); try again.perform([.changeBlock(id: hers.id, from: hers.span, to: span(34, 35.25))]); pass(); let more = lentTo(900)
        marta(false); let undone = try again.perform([.changeBlock(id: hers.id, from: from, to: to)]); pass()
        try check("sync: a quarter lent goes back though nobody is invited any more, over \(name) (\(again.outcome(of: undone.id)?.reason ?? "-"))", more && lentTo(0) && again.outcome(of: undone.id) == .done
            && google("Con Marta").first.flatMap { CalendarDates.parse($0.end) } == hour(35) && service.told.isEmpty)
    }
    // Paused and gone on with several times with no network: what ends sooner comes with a pause, and there is nothing to complain of.
    marta(true); stand(at: 34.6)
    let several = try again.perform([.changeBlock(id: hers.id, from: hers.span, to: span(34, 34.9)), .pauseWork(block: hers.id, title: "Con Marta", since: hour(34.5), at: hour(34.6))]); pass()
    try check("sync: a block with guests paused with an earlier end is just paused (\(again.outcome(of: several.id)?.reason ?? "-"))", again.outcome(of: several.id) == .done && organizer.openSession?.phase == "paused" && lentTo(-360)
        && google("Con Marta").first.flatMap { CalendarDates.parse($0.end) } == hour(35))
    organizer.finishOpen(); stand(at: 22.2)
    service.events.removeAll { $0.title == "Con Marta" }; organizer.render(); pass()
    // Made shorter there, and somebody invited since: the iPhone asks for the opposite, and it is known what it takes back.
    service.events.append(fixture.event("Con Eva", hour(34), hour(35), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4")))); organizer.render(); pass()
    let short = again.picture.blocks.first { $0.title == "Con Eva" }!
    stand(at: 34.25); try again.perform([.startWork(block: short.id, at: hour(34.25))]); pass()
    try again.perform(all: [([.changeBlock(id: short.id, from: short.span, to: span(34, 34.75))], "Con Eva")]); pass()
    let shorter = google("Con Eva").first.flatMap { CalendarDates.parse($0.end) } == hour(34.75), rest = organizer.openSession.map { organizer.secondsLeft($0) }
    let newcomer = service.events.firstIndex { $0.title == "Con Eva" }!
    service.events[newcomer].hasOtherAttendees = true; service.events[newcomer].attendees = [CalendarAttendee(email: "eva@example.com", name: "Eva")]; organizer.render(); pass()
    let regret = try again.perform(all: [([.changeBlock(id: short.id, from: span(34, 34.75), to: short.span)], "Con Eva")])[0]; pass()
    try check("sync: invited after making it shorter, its «Deshacer» does not lengthen the timer alone (\(again.outcome(of: regret.id)?.reason ?? "-"))", shorter && regret.undoes != nil
        && again.outcome(of: regret.id)?.reason == "Tiene invitados: cámbialo en el Mac" && organizer.openSession.map { organizer.secondsLeft($0) } == rest && service.told.isEmpty)
    try again.dismiss(regret.id)
    organizer.finishOpen(); stand(at: 22.2)
    service.events.removeAll { $0.title == "Con Eva" }; organizer.render(); pass()

    // A quarter lent, a meeting right behind and two pauses: the timer keeps what it had left however they come, and a quarter taken back goes back also in a pause.
    // The orders are the ones the iPhone makes (`testEndingSoonerSaysWhetherItWasThePauses`).
    func alba(_ name: String, left: Double, _ steps: (String, SyncSpan) throws -> Void) throws {
        service.events += [fixture.event("Con Alba", hour(34), hour(35), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4")), guests: true), fixture.event("Cita", hour(35.25), hour(36), foreign: true)]
        stand(at: 34); organizer.render(); pass()
        let block = again.picture.blocks.first { $0.title == "Con Alba" }!, before = again.notices.count
        try again.perform([.startWork(block: block.id, at: hour(34))]); pass()
        stand(at: 34.1); try again.perform([.changeBlock(id: block.id, from: block.span, to: span(34, 35.25))]); pass()
        let lent = organizer.openSession.map { abs(organizer.secondsLeft($0) - 69 * 60) < 1 } == true
        try steps(block.id, block.span); stand(at: 34.6); pass()
        let rest = organizer.openSession.map { organizer.secondsLeft($0) } ?? -1
        try check("sync: a quarter lent with a meeting behind, \(name) (\(rest / 60), \(again.notices.map(\.reason)))", lent && abs(rest - left * 60) < 2 && again.notices.count == before
            && google("Con Alba").first.flatMap { CalendarDates.parse($0.end) } == hour(35) && service.told.isEmpty)
        organizer.finishOpen(); stand(at: 22.2); service.events.removeAll { ["Con Alba", "Cita"].contains($0.title) }; organizer.render(); pass()
    }
    func rests(_ id: String, _ since: Double, _ at: Double) -> SyncOp { .pauseWork(block: id, title: "Con Alba", since: hour(since), at: hour(at)) }
    for late in [false, true] {
        try alba("paused twice with the app open, \(late ? "all of it late" : "each as it happens")", left: 54) { id, planned in
            for (at, ops) in [(34.2, [rests(id, 34, 34.2)]), (34.3, [.changeBlock(id: id, from: planned, to: span(34, 34.9)), .startWork(block: id, at: hour(34.3))]), (34.4, [rests(id, 34.3, 34.4)]),
                              (34.55, [.changeBlock(id: id, from: late ? span(34, 34.9) : planned, to: late ? span(34, 34.75) : span(34, 34.85)), .startWork(block: id, at: hour(34.55))])] as [(Double, [SyncOp])] {
                stand(at: at); try again.perform(ops); if !late { pass() }
            }
        }
    }
    try alba("paused twice on the lock screen", left: 54) { id, planned in
        stand(at: 34.6); try again.perform(all: [[rests(id, 34, 34.2)], [.startWork(block: id, at: hour(34.3))], [rests(id, 34.3, 34.4)], [.changeBlock(id: id, from: planned, to: span(34, 34.75)), .startWork(block: id, at: hour(34.55))]].map { ($0, "Con Alba") })
    }
    try alba("paused three times and still", left: 56) { id, planned in
        stand(at: 34.6); try again.perform(all: [[rests(id, 34, 34.2)], [.startWork(block: id, at: hour(34.3))], [rests(id, 34.3, 34.4)], [.startWork(block: id, at: hour(34.55))], [rests(id, 34.55, 34.55 + 1.0 / 60), .changeBlock(id: id, from: planned, to: span(34, 34.75))]].map { ($0, "Con Alba") })
    }
    // The stretch this Mac never saw going on is written apart, and the timer does not have it.
    try alba("gone on with and paused again before it could leave", left: 63) { id, planned in
        stand(at: 34.2); try again.perform([rests(id, 34, 34.2)]); pass()
        stand(at: 34.45); try again.perform([rests(id, 34.35, 34.45), .changeBlock(id: id, from: planned, to: span(34, 34.85))]); pass()
    }
    try alba("taken back in a pause", left: 48) { id, planned in
        stand(at: 34.2); try again.perform([rests(id, 34, 34.2)]); pass()
        try again.perform([.changeBlock(id: id, from: span(34, 35.25), to: planned)]); pass()
    }
    try alba("taken back and paused at once", left: 48) { id, planned in
        stand(at: 34.2); try again.perform(all: [([.changeBlock(id: id, from: planned, to: span(34, 34.75))], "Con Alba"), ([rests(id, 34, 34.2)], "Con Alba")]); pass()
    }

    // His own block, begun with this Mac asleep: it makes room for the pause by itself, and what comes behind still speaks of the end it had.
    for still in [false, true] {
        service.events += [fixture.event("Sin Alba", hour(34), hour(35), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t4"))), fixture.event("Cita", hour(35.25), hour(36), foreign: true)]
        stand(at: 33.9); organizer.render(); pass()
        let own = again.picture.blocks.first { $0.title == "Sin Alba" }!.id, before = again.notices.count, sooner = SyncOp.changeBlock(id: own, from: span(34, 35), to: span(34, 34.95))
        func paused(_ since: Double, _ at: Double) -> SyncOp { .pauseWork(block: own, title: "Sin Alba", since: hour(since), at: hour(at)) }
        stand(at: 34.6)
        try again.perform(all: ([[.startWork(block: own, at: hour(34))], [paused(34, 34.2)]] + (still ? [[.startWork(block: own, at: hour(34.5))], [paused(34.5, 34.55), sooner]] : [[sooner, .startWork(block: own, at: hour(34.5))]])).map { ($0, "Sin Alba") }); pass()
        try check("sync: his own block with a meeting behind, begun late here, \(still ? "ends up paused" : "goes on") (\(organizer.openSession?.phase ?? "-"), \(again.notices.map(\.reason)))", again.notices.count == before
            && organizer.openSession?.phase == (still ? "paused" : "running") && organizer.openSession.flatMap(organizer.sessionBlock).map { id in google("Sin Alba").contains { $0.eventID == id } } == true)
        organizer.finishOpen(); stand(at: 22.2); service.events.removeAll { ["Sin Alba", "Cita"].contains($0.title) }; organizer.render(); pass()
    }

    // Deliveries. The iPhone's «Hecho» goes as `removeReminder`, also from one still queued by an older app.
    let board = TaskOrigin.notion(workspace: "w", database: "d"), soon = TaskDue(date: OrganizerFixture.day(hour(9), 2))
    let pages = TaskSourceFake(origin: board, key: "notion/w", items: [TaskItem(origin: board, originID: "n1", title: "Entregar la memoria", labels: ["entrega"], due: soon, version: "v1")])
    source.items["e1"] = TaskItem(origin: .todoist, originID: "e1", title: "Entregar la práctica", labels: ["entrega"], due: soon, version: "v1")
    organizer.services.sources.append(pages)
    organizer.tasks.replace(TaskSyncEngine(store: organizer.tasks.store, sources: organizer.services.sources, now: organizer.now, calendar: organizer.calendar, sleep: shortPause))
    wait { await organizer.refresh() }; pass()
    for (place, key, title) in [(source, "e1", "Entregar la práctica"), (pages, "n1", "Entregar la memoria")] {
        guard let delivery = again.picture.reminders.first(where: { $0.title == title }) else { try check("sync: the iPhone has «\(title)»", false); continue }
        try again.perform([.removeReminder(delivery)]); pass()
        let done = place.items[key]?.completed, gone = !again.picture.reminders.contains { $0.id == delivery.id }
        try again.perform([.addReminder(delivery)]); pass()
        try check("sync: «Hecho» on «\(title)» completes it, never deletes it, and «Deshacer» opens it again", done == true && gone && place.items[key]?.completed == false
            && again.picture.reminders.contains(delivery) && !place.writes.contains { $0.change == .delete && $0.originID == key } && memos.items.isEmpty && again.notices.isEmpty)
    }

    // Opened again in an order that Google then refuses: it goes back to done, and is not taken for something that order made.
    let handed = again.picture.reminders.first { $0.title == "Entregar la práctica" }!
    try again.perform([.removeReminder(handed)]); pass()
    service.rejectedCreates = ["Rechazado"]
    let half = try again.perform([.addReminder(handed), .createBlock(id: "medias", title: "Rechazado", span: span(23, 23.5), tasks: [])]); pass()
    service.rejectedCreates = []
    let told = again.notices.map(\.id) == [half.id]
    try again.dismiss(half.id)
    try check("sync: a delivery reopened by an order that is taken back is done again, never deleted", told && google("Rechazado").isEmpty && source.items["e1"]?.completed == true
        && !source.writes.contains { $0.change == .delete && $0.originID == "e1" })

    // «Create» of a task that was already there makes nothing; its order refused, the task is not that order's to delete.
    let call = again.picture.tasks.first { $0.title == "Llamar al gestor" }!
    service.rejectedCreates = ["Rechazado"]
    let twice = try again.perform([.createTask(id: call.id, title: call.title, due: call.due, detail: SyncTaskDetail(priority: call.priority)), .createBlock(id: "medias-2", title: "Rechazado", span: span(23, 23.5), tasks: [])]); pass()
    service.rejectedCreates = []
    let said = again.notices.map(\.id) == [twice.id]
    try again.dismiss(twice.id)
    try check("sync: an order taken back never deletes a task it did not make", said && source.items["t3"] != nil && !source.writes.contains { $0.change == .delete && $0.originID == "t3" })

    // Beyond the photo, and with a project and priority.
    source.items["t2"]?.project = "Tienda"
    let far = try again.perform([.createTask(id: "lejos-t", title: "Presentar cuentas", due: nil, detail: SyncTaskDetail(project: "tienda", priority: 1)),
        .createBlock(id: "lejos", title: "Presentar cuentas", span: span(20 * 24 + 10, 20 * 24 + 11), tasks: [SyncBlockTask(id: "lejos-t", title: "Presentar cuentas")])]); pass()
    let there = google("Presentar cuentas").count, urgent = organizer.tasks.item(id: "lejos-t")?.priority
    try again.perform([.changeBlock(id: "lejos", from: span(20 * 24 + 10, 20 * 24 + 11), to: span(20 * 24 + 12, 20 * 24 + 13))]); pass()
    let movedFar = google("Presentar cuentas").first.flatMap { CalendarDates.parse($0.start) } == hour(20 * 24 + 12)
    try again.perform([.changeBlock(id: "lejos", from: span(20 * 24 + 12, 20 * 24 + 13), to: span(20 * 24 + 10, 20 * 24 + 11))]); pass()
    try again.undo(far.id); pass()
    try check("sync: twenty days ahead it is the same, with its priority and its undo", there == 1 && urgent == 1 && movedFar && google("Presentar cuentas").isEmpty && organizer.tasks.item(id: "lejos-t") == nil && again.notices.isEmpty)
    let unknown = try again.perform([.createTask(id: "marte", title: "Nada", due: nil, detail: SyncTaskDetail(project: "Marte"))]); pass()
    try check("sync: an unknown project is said, not lost", again.outcome(of: unknown.id) == .refused("No hay un proyecto «Marte»") && again.notices.first?.order?.title == "Nada")
    try again.dismiss(unknown.id)

    // Google answering later, as it really does.
    service.createsShown = true; service.writeDelay = 0.05
    try again.perform([.createBlock(id: "lento", title: "Lento", span: span(12, 13), tasks: [])]); pass()
    try again.perform([.changeBlock(id: "lento", from: span(12, 13), to: span(13, 14))]); pass()
    try check("sync: with Google in the background it is the same", google("Lento").count == 1 && again.picture.blocks.first { $0.id == "lento" }?.span == span(13, 14) && again.notices.isEmpty)
    service.writeDelay = 0.4; service.fails = true; organizer.sync!.patience = 0.05
    let slow = try again.perform([.changeBlock(id: "lento", from: span(13, 14), to: span(15, 16))]); pass()
    let believed = again.outcome(of: slow.id)
    spin(timeout: 3) { google("Lento").first.flatMap { CalendarDates.parse($0.start) } == hour(13) }; service.fails = false; pass(); pass()
    try check("sync: refused after being given as done: the phone is told and shows Google's hour", believed == .done && again.notices.map(\.id) == [slow.id] && again.picture.blocks.first { $0.id == "lento" }?.span == span(13, 14))
    try again.dismiss(slow.id)
    // Several changes to a slow Google leave together: the second does not wait for the answer to the first.
    service.writeDelay = 0.3; organizer.sync!.patience = 5; service.mostUnanswered = 0
    try again.perform((0..<5).map { .createBlock(id: "junto-\($0)", title: "Junto", span: span(Double($0) * 0.25, Double($0) * 0.25 + 0.25), tasks: []) } + [.changeBlock(id: "lento", from: span(13, 14), to: span(12, 13)), .changeBlock(id: "hecho", from: span(8, 9), to: span(7, 8))]); pass()
    try check("sync: a batch waits for Google once, not change by change", service.mostUnanswered == 2 && google("Junto").count == 5 && again.notices.isEmpty)
    try again.perform([.changeBlock(id: "lento", from: span(12, 13), to: span(13, 14))]); pass()
    service.writeDelay = 0; service.createsShown = false

    // Claude, through a folder, beside the phone.
    organizer.stopSync()
    let folder = root.appendingPathComponent("claude"), claude = try SyncClient(transport: FolderSyncTransport(folder), folder: root.appendingPathComponent("claude-own"))
    try organizer.startSync(["icloud": shelf3, "local": FolderSyncTransport(folder)])
    spin { organizer.sync!.desk.inboxCount == 0 && FileManager.default.fileExists(atPath: folder.appendingPathComponent("photo.json").path) }
    wait { await claude.sync() }
    let whole = claude.picture.reading(of: hour(9), calendar: .current), asked = Date()
    let plan = try claude.perform([.createTask(id: "c1", title: "Preparar examen", due: SyncDue(day: day)), .createBlock(id: "c2", title: "Preparar examen", span: span(6, 7), tasks: [SyncBlockTask(id: "c1", title: "Preparar examen")]),
        .changeBlock(id: "lento", from: span(13, 14), to: span(14, 15))], reading: [whole], title: "Organizar la mañana")
    wait { await claude.sync() }
    spin(timeout: 5) { wait { await claude.sync() }; return claude.outcome(of: plan.id) != nil }
    let took = Date().timeIntervalSince(asked); print("sync: a batch of Claude answered in s", took)
    try check("sync: Claude's batch goes in whole, without waiting for the minute", claude.outcome(of: plan.id) == .done && google("Preparar examen").count == 1 && claude.picture.blocks.first { $0.id == "lento" }?.span == span(14, 15) && inTime(took, under: 3))
    try claude.undo(plan.id); wait { await claude.sync() }; spin(timeout: 15) { wait { await claude.sync() }; return claude.pending.isEmpty }; pass()
    try check("sync: and one undo takes it all back, also on the phone", google("Preparar examen").isEmpty && claude.notices.isEmpty && !claude.picture.tasks.contains { $0.id == "c1" } && again.picture == claude.picture)

    // Cost with a large list.
    for n in 0..<250 { source.items["x\(n)"] = TaskItem(origin: .todoist, originID: "x\(n)", title: "Tarea de tamaño real número \(n)", project: "Universidad", version: "v1") }
    for n in 0..<126 { service.events.append(fixture.event("Bloque \(n)", hour(Double(n / 9 * 24 + 8 + n % 9)), hour(Double(n / 9 * 24 + 9 + n % 9)))) }
    wait { await organizer.refresh() }
    var times: [Double] = []
    for _ in 0..<15 { let from = DispatchTime.now().uptimeNanoseconds; _ = organizer.sync!.picture(); times.append(Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6) }
    print("sync: photo of 255 tasks and 130 blocks, median ms", times.sorted()[7])
    try check("sync: taking the photo costs under 50 ms", inTime(times.sorted()[7], under: 50))
}
