import AppKit
@testable import DesktopComposition
import CalendarDomain
@testable import SyncDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

private final class Slate: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

/// «Sin asignar» in the composed app: what is nobody's is seen nowhere else, and taking it, here or on the iPhone, is one gesture that can be taken back.
@MainActor func organizerFreeChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    func item(_ id: String, _ title: String, _ priority: Int, claim: TaskClaim?, backlog: Bool = false) -> TaskItem {
        var item = TaskItem(origin: .todoist, originID: id, title: title, project: "Tienda", priority: priority, labels: backlog ? [TaskLabels.someday] : [], status: backlog ? "Backlog" : "Por hacer", version: "v1", url: "https://example.com/" + id)
        item.claim = claim; return item
    }
    let fixture = try OrganizerFixture(root, tasks: [item("mine", "Preparar demo", 2, claim: nil), item("f1", "Abrir en otro país", 1, claim: .free), item("f2", "Fotos del catálogo", 2, claim: .free),
                                                     item("f3", "Otra pasarela", 3, claim: .free, backlog: true), item("f4", "Etiquetas", 3, claim: .free), item("f5", "Carteles", 3, claim: .free)])
    let organizer = fixture.organizer, source = fixture.source, column = organizer.screen.column, clock = fixture.clock
    defer { organizer.stopSync() }
    clock.now = fixture.at(9).timeIntervalSince1970 * 1000
    guard try fixture.start() else { throw NSError(domain: "organizer did not start", code: 1) }
    organizer.showSlot(fixture.at(9)); organizer.render()
    func undo() {
        _ = fixture.app.shell.handleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
            context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
    }
    func free(_ id: String) -> TaskItem? { organizer.tasks.free.first { $0.originID == id } }
    func mine(_ id: String) -> TaskItem? { organizer.tasks.items.first { $0.originID == id } }
    try check("free: only his tasks are tasks for the rest of the app", organizer.tasks.items.map(\.originID) == ["mine"] && organizer.tasks.free.count == 5 && organizer.workTasks.count == 1
        && column.items.map(\.originID) == ["mine"] && column.free.count == 5 && organizer.tasks.item(id: free("f1")!.id) == nil)

    // Its heading takes the place of the date, that is a button of its own.
    column.showsFree = true
    try fixture.render(NSSize(width: 1180, height: 760), to: root.appendingPathComponent("sin-asignar.png"))
    try check("free: shown, the date is not over its heading", organizer.screen.title.isHidden)
    column.showsFree = false; organizer.render(); organizer.screen.layoutSubtreeIfNeeded()
    try check("free: and it is back with his", !organizer.screen.title.isHidden)

    organizer.takeTask(free("f1")!.id)
    try check("free: taken, it is in his list with the gesture, before its board answers", mine("f1") != nil && free("f1") == nil)
    try check("free: and its board has it", spin { source.items["f1"]?.claim == nil && organizer.tasks.moving.isEmpty } && shellNotice(fixture).contains("Asignada a ti."))
    undo()
    try check("free: ⌘Z gives it back", spin { source.items["f1"]?.claim == .free && free("f1") != nil && mine("f1") == nil })

    let backlog = free("f3")!.id
    organizer.takeTask(backlog)
    try check("free: out of the Backlog it is among what he has to do, not in «Más adelante»", spin { source.items["f3"]?.status == "Por hacer" && organizer.tasks.moving.isEmpty } && mine("f3")?.labels.isEmpty == true)
    undo()
    try check("free: and goes back to it", spin { source.items["f3"]?.status == "Backlog" && free("f3") != nil })

    // Dropped on an hour: taken, with its block, and both back with one «Deshacer».
    let dropped = free("f2")!.id, before = fixture.service.events.count
    try check("free: over the day it says what the drop will do", organizer.dropPreview(dropped, at: fixture.at(15, 30), block: nil).map { $0.action == "Asignarme" && $0.start == fixture.at(15, 30) && $0.end == fixture.at(16, 30) } == true)
    organizer.dropTask(dropped, at: fixture.at(15, 30))
    try check("free: dropped on an hour, it is his and has its block there", spin { source.items["f2"]?.claim == nil && fixture.service.events.count == before + 1 && organizer.tasks.moving.isEmpty }
        && organizer.composing == nil && fixture.service.events.last.map { CalendarDates.parse($0.start) == fixture.at(15, 30) } == true
        && organizer.state.blockTasks.values.contains { $0.map(\.taskID) == [dropped] })
    spin(timeout: 1) { shellNotice(fixture).contains("15:30") }
    try check("free: and it says so (\(shellNotice(fixture)))", shellNotice(fixture).contains("Asignada a ti, a las 15:30."))
    undo()
    try check("free: one «Deshacer» takes back the block and the task", spin { source.items["f2"]?.claim == .free && fixture.service.events.count == before && free("f2") != nil })

    // Somebody else was faster.
    source.items["f4"]?.claim = .other; source.items["f4"]?.version = "v2"
    organizer.takeTask(free("f4")!.id)
    try check("free: one that somebody else has just taken is said, and is in no list", spin { shellNotice(fixture).contains("ya la tiene otra persona") } && mine("f4") == nil && free("f4") == nil
        && source.items["f4"]?.claim == .other && !organizer.screen.column.rows.values.contains { $0.item.originID == "f4" })

    // No network: it waits, and goes by itself.
    source.gone = true; organizer.takeTask(free("f5")!.id); spin(timeout: 0.3) { false }
    let waits = mine("f5") != nil && source.items["f5"]?.claim == .free
    source.gone = false; Task { await organizer.refresh() }
    try check("free: with no connection it is his here, and there when it comes back", spin(timeout: 15) { source.items["f5"]?.claim == nil } && waits)

    // The iPhone.
    let shelf = MemorySyncTransport(), phone = try SyncClient(transport: shelf, queue: Slate(), photo: Slate(), now: { Date(timeIntervalSince1970: clock.now / 1000) })
    func round() { var over = false; Task { await phone.sync(); await organizer.sync!.desk.sync(); await phone.sync(); await organizer.sync!.desk.sync(); over = true }; spin(timeout: 20) { over } }
    try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 2; round()
    let seen = phone.picture.free ?? []
    try check("free: the iPhone gets them apart, with the Backlog marked and where they are", Set(seen.map(\.title)) == ["Abrir en otro país", "Fotos del catálogo", "Otra pasarela"]
        && seen.first { $0.title == "Otra pasarela" }?.backlog == true && seen.allSatisfy { $0.page != nil } && !phone.picture.tasks.contains { task in seen.contains { $0.id == task.id } })
    let asked = try phone.perform([.claimTask(id: backlog, title: "Otra pasarela", backlog: true, taken: true)])
    try check("free: taken on the iPhone, it is there at once in his list", phone.picture.tasks.contains { $0.id == backlog } && phone.picture.free?.contains { $0.id == backlog } == false)
    round()
    try check("free: and the Mac takes it on its board", source.items["f3"]?.claim == nil && source.items["f3"]?.status == "Por hacer" && mine("f3") != nil && phone.outcome(of: asked.id) == .done && phone.pending.isEmpty)
    try phone.undo(asked.id); round()
    try check("free: undone there, it is nobody's, in the Backlog, and never deleted", source.items["f3"]?.claim == .free && source.items["f3"]?.status == "Backlog" && phone.notices.isEmpty && phone.picture == organizer.sync!.picture())
    source.items["f1"]?.claim = .other; source.items["f1"]?.version = "v9"
    let late = try phone.perform([.claimTask(id: free("f1")!.id, title: "Abrir en otro país", backlog: false, taken: true)]); round()
    try check("free: one that somebody else took meanwhile is refused, with why", phone.outcome(of: late.id) == .conflict("Ya la tiene otra persona") && source.items["f1"]?.claim == .other && !phone.picture.tasks.contains { $0.title == "Abrir en otro país" })
}
