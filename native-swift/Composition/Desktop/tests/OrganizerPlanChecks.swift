import AppKit
@testable import DesktopComposition
import CalendarDomain
import CaptureDomain
@testable import CaptureUI
import RoutinesDomain
@testable import SyncDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI

private final class Page: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

/// «Bilbao», the 7th, with what has to be done for it: in the strip over its days, in the list under its name, and the same on the iPhone.
@MainActor func organizerPlanChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    func item(_ id: String, _ title: String, _ priority: Int = 4, due: String? = nil) -> TaskItem {
        TaskItem(origin: .todoist, originID: id, title: title, project: "Personal", priority: priority, due: due.map { TaskDue(date: $0) }, version: "v1")
    }
    let fixture = try OrganizerFixture(root, tasks: [item("vuelo", "Coger el avión de vuelta"), item("dormir", "Ver dónde dormimos"), item("luz", "Pagar la luz")])
    let organizer = fixture.organizer, service = fixture.service, source = fixture.source, screen = organizer.screen, column = screen.column
    defer { organizer.stopSync(); organizer.stop() }
    fixture.clock.now = fixture.at(9).timeIntervalSince1970 * 1000
    func on(_ days: Int) -> Date { organizer.calendar.date(byAdding: .day, value: days, to: fixture.today)! }
    func key(_ days: Int) -> String { RoutineDays.key(on(days), organizer.calendar) }
    func id(_ origin: String) -> String { organizer.tasks.items.first { $0.originID == origin }!.id }
    func undo() {
        _ = fixture.app.shell.handleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
    }
    var bilbao = fixture.event("Bilbao", on(4), on(5)), ana = fixture.event("Ana", on(1), on(4)), fair = fixture.event("Festivo", on(2), on(3), foreign: true)
    bilbao.allDay = true; ana.allDay = true; fair.allDay = true
    service.events = [bilbao, ana, fair]
    guard try fixture.start() else { throw NSError(domain: "organizer did not start", code: 1) }
    organizer.mode = .week; organizer.anchor = on(3); organizer.render(); screen.layoutSubtreeIfNeeded()

    let offered = column.context.blocks.map(\.label)
    try check("plans: a row can go inside each of his, by its name and its days (\(offered))", offered.count == 2 && offered[0].hasPrefix("Ana · ") && offered[0].contains(" a ") && offered[1].hasPrefix("Bilbao · "))
    column.onAddToBlock?(id("vuelo"), bilbao.eventID); column.onAddToBlock?(id("dormir"), bilbao.eventID)
    func group(_ title: String) -> [String] { column.listing.sections.first { $0.title == title }?.items.map(\.originID) ?? [] }
    column.toggleParked()
    try check("plans: what is for Bilbao is read under Bilbao, and nothing is written in its origin", Set(group("Bilbao")) == ["vuelo", "dormir"] && group("Siguiente") == ["luz"] && source.writes.isEmpty && organizer.tasks.units.isEmpty)
    func asks(_ event: CalendarEvent) -> Bool? { screen.planner.state.allDay.first { $0.id == event.eventID }?.asks }
    try check("plans: it asks for something while something is left; one only to be known does not", asks(bilbao) == true && asks(ana) == false && asks(fair) == false)
    try fixture.render(NSSize(width: 1180, height: 760), to: root.appendingPathComponent("semana.png"))
    organizer.mode = .day; organizer.anchor = on(4); organizer.render()
    try fixture.render(NSSize(width: 1180, height: 760), to: root.appendingPathComponent("dia.png"))
    try check("plans: its card has them, to be ticked there", organizer.blockDetail(bilbao.eventID)?.blockTasks.map(\.title) == ["Coger el avión de vuelta", "Ver dónde dormimos"])

    column.onAddToBlock?(id("vuelo"), ana.eventID)
    let moved = organizer.checklist(ana) == [id("vuelo")] && organizer.checklist(bilbao) == [id("dormir")]
    undo()
    try check("plans: in one place only, and «Deshacer» puts it back", moved && organizer.checklist(ana).isEmpty && Set(organizer.checklist(bilbao)) == [id("vuelo"), id("dormir")])
    column.onPlace(id("dormir"), .someday, nil)
    try check("plans: put by hand among the ones without a day, it is no longer for that", spin { !organizer.checklist(bilbao).contains(id("dormir")) && group("Bilbao") == ["vuelo"] })
    column.onAddToBlock?(id("dormir"), bilbao.eventID); column.onPlace(id("dormir"), .next, nil)
    try check("plans: what he says is next is done now, and still for Bilbao", organizer.checklist(bilbao).contains(id("dormir")) && spin { group("Siguiente").contains("dormir") })

    // The iPhone.
    let shelf = MemorySyncTransport(), phone = try SyncClient(transport: shelf, queue: Page(), photo: Page(), now: { Date(timeIntervalSince1970: fixture.clock.now / 1000) })
    func wait(_ work: @escaping @MainActor () async -> Void) { var over = false; Task { await work(); over = true }; spin(timeout: 20) { over } }
    func round() { wait { await phone.sync(); await organizer.sync!.desk.sync(); await phone.sync(); await organizer.sync!.desk.sync() } }
    try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 2; round()
    func plan(_ title: String) -> SyncReminder? { (phone.picture.reminders + (phone.picture.further ?? [])).first { $0.title == title } }
    try check("plans: the iPhone has them with their days and what is inside", plan("Bilbao")?.due.day == key(4) && plan("Bilbao")?.until == nil && Set(plan("Bilbao")?.tasks?.map(\.title) ?? []) == ["Coger el avión de vuelta", "Ver dónde dormimos"]
        && plan("Ana")?.until == key(3) && plan("Ana")?.tasks == [] && plan("Festivo")?.tasks == nil)
    let far = SyncReminder(id: "event:boda-1", title: "Boda de Luis", due: SyncDue(day: key(120)), until: key(121), tasks: [SyncBlockTask(id: "traje", title: "Comprar el traje")])
    let made = try phone.perform([.createTask(id: "traje", title: "Comprar el traje", due: nil), .setPlan(from: nil, to: far)]); round()
    let wedding = service.events.first { $0.title == "Boda de Luis" }
    try check("plans: made on the iPhone months ahead, it is in Google once, over its two days and with its task", service.events.filter { $0.title == "Boda de Luis" }.count == 1 && wedding?.allDay == true && wedding.flatMap { CalendarDates.parse($0.end) } == on(122)
        && phone.outcome(of: made.id) == .done && plan("Boda de Luis")?.id == "event:boda-1" && plan("Boda de Luis")?.tasks?.map(\.id) == ["traje"] && organizer.openSession == nil)
    var other = plan("Boda de Luis")!; let seen = other; other.title = "Boda de Luis y Ana"; other.due.day = key(127); other.until = nil
    try phone.perform([.setPlan(from: seen, to: other)]); round()
    try check("plans: another name and another day, with the same inside (\(phone.picture.further?.map { "\($0.title) \($0.due.day) \($0.until ?? "-") \($0.tasks?.map(\.id) ?? [])" } ?? []), \(phone.notices.map(\.reason)), \(service.events.map(\.title)))", plan("Boda de Luis y Ana")?.due.day == key(127) && plan("Boda de Luis y Ana")?.until == nil && plan("Boda de Luis y Ana")?.tasks?.map(\.id) == ["traje"] && !service.events.contains { $0.title == "Boda de Luis" })
    let gone = try phone.perform([.setPlan(from: plan("Boda de Luis y Ana"), to: nil)]); round()
    let away = !service.events.contains { $0.title.hasPrefix("Boda") } && organizer.tasks.item(id: "traje") != nil
    try phone.undo(gone.id); round()
    try check("plans: taken away its tasks stay in the list; and it comes back with them", away && service.events.filter { $0.title == "Boda de Luis y Ana" }.count == 1 && plan("Boda de Luis y Ana")?.tasks?.map(\.id) == ["traje"])
    try phone.perform([.completeTask(id: id("vuelo"), done: true), .completeTask(id: id("dormir"), done: true)]); round(); organizer.render()
    try check("plans: with nothing left it only says what day it is", asks(bilbao) == false && plan("Bilbao")?.tasks?.allSatisfy(\.done) == true)

    // Said whole in the field.
    var answer: String?
    organizer.services.reader = CaptureReader(url: "https://lector.example", key: "k")
    func reply(_ text: String?) { let data = text.map { Data($0.utf8) }; organizer.services.ask = { _ in data } }
    func say(_ text: String) { organizer.openCapture(); organizer.capture.text = text; organizer.capture.save() }
    let words = "Me voy a Lisboa dentro de diez días, hay una cena y no sé todavía cómo ir ni dónde me quedo"
    answer = "{\"planes\":[{\"nombre\":\"Lisboa\",\"dia\":\"\(key(10))\",\"hasta\":null}],\"citas\":[{\"titulo\":\"Cena en Alfama\",\"dia\":\"\(key(10))\",\"hora\":\"21:00\",\"minutos\":120,\"plan\":\"Lisboa\"}],\"tareas\":[{\"titulo\":\"Cómo ir\",\"dia\":null,\"plan\":\"Lisboa\"},{\"titulo\":\"Dónde me quedo\",\"dia\":null,\"plan\":\"Lisboa\"}]}"
    reply(answer); say(words)
    func lisbon() -> [String] { organizer.plans(organizer.now()).first { $0.title == "Lisboa" }.map(organizer.checklist)?.compactMap { organizer.tasks.item(id: $0)?.title } ?? [] }
    try check("plans: said whole, each thing goes to its place", spin { lisbon() == ["Cómo ir", "Dónde me quedo"] && service.events.contains { $0.title == "Cena en Alfama" && !$0.allDay } } && !source.items.values.contains { $0.title == words })
    let kept = services(organizer)
    try check("plans: and nothing is left waiting on disk", !kept)
    _ = spin { shellNotice(fixture).contains("«Lisboa»: 3 cosas") }; undo()
    let whole = spin(timeout: 4) { lisbon().isEmpty && !service.events.contains { ["Lisboa", "Cena en Alfama"].contains($0.title) } && source.items.values.contains { $0.title == words && !$0.completed } }
    try check("plans: badly understood, «Deshacer» leaves it as he said it (\(lisbon()), \(service.events.map(\.title)), \(source.items.values.map(\.title)), \(shellNotice(fixture)))", whole)
    reply(nil); let unread = words + " tampoco"; say(unread)
    try check("plans: with no answer it is in the list as he said it", spin { source.items.values.contains { $0.title == unread } } && !services(organizer))
}
@MainActor private func services(_ organizer: DesktopOrganizer) -> Bool { FileManager.default.fileExists(atPath: organizer.services.directory.appendingPathComponent("dicho.json").path) }
