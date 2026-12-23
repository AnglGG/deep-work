import Foundation
@testable import AppShell
@testable import DesktopComposition
@testable import SyncDomain
import TasksDomain

private final class Page: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

/// Done and taken back while the origin does not answer: when it comes back nothing has changed there, whichever way it was asked.
@MainActor func offlineUndoChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var wrong: [String] = [], count = 0
    for door in Door.allCases { for change in Change.allCases { for outage in Outage.allCases { for reopened in [false, true] {
        // The answers of a batch the Mac takes back by itself come before anybody could close the app.
        if door == .batch, reopened { continue }
        // T3 deletes no task.
        if door == .t3, change == .delete { continue }
        advanced(); count += 1
        let name = "\(door.rawValue) · \(change.rawValue) · \(outage.rawValue)\(reopened ? " · reabierta" : "")"
        var what: String?
        do { what = try offlineUndo(root.appendingPathComponent("\(count)"), door, change, outage, reopened) } catch { what = "\(error)" }
        if let what { wrong.append("\(name): \(what)"); fputs(wrong.last! + "\n", stderr) }
    } } } }
    try check("Done and undone with no network, \(count) ways: once it is back nothing has changed in the origin (\(wrong.count) wrong: \(wrong.prefix(3)))", wrong.isEmpty)
}

private enum Door: String, CaseIterable { case mac = "⌘Z del Mac", phone = "Deshacer del iPhone", batch = "orden que se deshace sola", t3 = "puerta de T3" }
private enum Change: String, CaseIterable { case complete = "completar", reopen = "reabrir", due = "fecha", title = "título", priority = "prioridad", create = "crear", delete = "borrar" }
private enum Outage: String, CaseIterable { case gone = "sin red", unheard = "sin poder escribir" }

/// nil: all as it was.
@MainActor private func offlineUndo(_ root: URL, _ door: Door, _ change: Change, _ outage: Outage, _ reopened: Bool) throws -> String? {
    var fixture = try OrganizerFixture(root); let source = fixture.source
    if change == .reopen { source.items["t4"]?.completed = true }
    // The engine tries again at once: offline there is nothing to wait for here.
    func hurry() { let organizer = fixture.organizer; organizer.tasks.replace(TaskSyncEngine(store: organizer.tasks.store, sources: [source], now: organizer.now, calendar: organizer.calendar, sleep: { _ in })) }
    hurry()
    guard try fixture.start() else { return "no arranca" }
    var organizer: DesktopOrganizer { fixture.organizer }
    defer { organizer.stopSync(); organizer.stop() }
    let shelf = MemorySyncTransport(), queue = Page(), clock = fixture.clock
    let phone = try SyncClient(transport: shelf, queue: queue, photo: Page(), now: { Date(timeIntervalSince1970: clock.now / 1000) })
    func wait(_ work: @escaping @MainActor () async -> Void) { var over = false; Task { await work(); over = true }; spin(timeout: 20) { over } }
    func round() { wait { for _ in 0..<2 { await phone.sync(); await organizer.sync!.desk.sync() }; await phone.sync() } }
    func origin() -> [String] { source.items.values.map { "\($0.title) \($0.completed ? "hecha" : "abierta") \($0.due?.date ?? "-") p\($0.priority) \($0.project)" }.sorted() }
    func away(_ yes: Bool) { if outage == .gone { source.gone = yes } else { source.down = yes } }
    try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 1; round()

    let id = fixture.taskID("t4"), item = organizer.tasks.item(id: id)!, before = origin()
    let due = item.due.map { SyncDue(day: $0.date, time: $0.time) }, today = OrganizerFixture.day(fixture.today)
    let op: SyncOp = switch change {
    case .complete: .completeTask(id: id, done: true)
    case .reopen: .completeTask(id: id, done: false)
    case .due: .setDue(task: id, from: due, to: SyncDue(day: today))
    case .title: .setTitle(task: id, from: item.title, to: "Otro nombre")
    case .priority: .setPriority(task: id, title: item.title, from: item.priority, to: 1)
    case .create: .createTask(id: "nueva", title: "Nueva", due: SyncDue(day: today), detail: SyncTaskDetail(priority: 1))
    case .delete: .deleteTask(id: id, title: item.title, due: due)
    }
    away(true)
    var undo: () -> Void = {}
    switch door {
    case .mac:
        switch change {
        case .complete, .reopen: organizer.complete(id)
        case .due: organizer.edit(id, [.setDue(TaskDue(date: today))])
        case .title: organizer.edit(id, [.setTitle("Otro nombre")])
        case .priority: organizer.edit(id, [.setPriority(1)])
        case .create: organizer.createFromColumn(title: "Nueva", due: TaskDue(date: today))
        case .delete: organizer.screen.column.onEdit(id, [.delete])
        }
        // It is offered once the change is kept, a moment later on a busy Mac; pressed before, the app says that it is still being kept.
        spin(timeout: 10) { fixture.app.shell.undoAction != nil }
        guard fixture.app.shell.undoAction != nil else { return "no ofrece deshacer" }
        undo = { try? fixture.app.shell.undoAction?() }
    case .phone:
        let order = try phone.perform([op]); round(); round()
        // The app's «Deshacer» asks for the opposite, as one more gesture.
        let back = order.undoing(at: organizer.now()) ?? [.createTask(id: id, title: item.title, due: due)]
        undo = { _ = try? phone.perform(back); round() }
    case .batch:
        fixture.service.rejectedCreates = ["Rechazado"]
        let start = fixture.at(20); try phone.perform([op, .createBlock(id: "no", title: "Rechazado", span: SyncSpan(start: start, end: start.addingTimeInterval(1800)), tasks: [])]); round()
        undo = { round() }
    case .t3:
        let read = organizer.sync!.picture().reading(of: fixture.today, calendar: .current), back = SyncOrder(device: "", number: 0, at: organizer.now(), ops: [op]).undoing(at: organizer.now())!
        wait { _ = try? await organizer.sync!.desk.submit([op], id: "ida", reading: [read]); await organizer.sync!.desk.sync() }
        undo = { wait { _ = try? await organizer.sync!.desk.submit(back, id: "vuelta", undoes: "ida") } }
    }
    spin(timeout: 0.15) { false }
    func reopen() throws {
        organizer.stopSync(); organizer.stop(); fixture = try OrganizerFixture(root, over: source); fixture.clock.now = clock.now; hurry()
        guard try fixture.start() else { throw NSError(domain: "no reabre", code: 1) }
        try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 1
    }
    // ⌘Z is forgotten on closing: there, it closes after it.
    if reopened, door != .mac { try reopen() }
    undo(); spin(timeout: 0.15) { false }
    // Taken back, nothing is on its way; closed in the middle of it, it would not be the app's to answer for.
    // A creation may have got there: it goes on being taken back until the origin says, and that is kept on disk.
    if door == .mac, !spin(timeout: 20, until: { !organizer.tasks.units.contains { $0.status.isPending && $0.status != .undoing } }) { return "deshecho, sigue en camino" }
    if reopened, door == .mac { try reopen() }
    away(false)
    for _ in 0..<3 { wait { await organizer.refresh() }; round() }
    spin(timeout: 0.05) { false }
    let after = origin()
    if after != before { return "en el origen \(Set(after).symmetricDifference(before).sorted())" }
    let shown = organizer.tasks.items.map { "\($0.title) \($0.completed ? "hecha" : "abierta") \($0.due?.date ?? "-") p\($0.priority) \($0.project)" }.sorted()
    if shown != before { return "en pantalla \(Set(shown).symmetricDifference(before).sorted())" }
    let left = organizer.tasks.units.filter(\.status.isPending)
    if !left.isEmpty { return "queda por salir \(left.map { "\($0.title) \($0.status)" })" }
    if !phone.pending.isEmpty { return "el iPhone sigue esperando \(phone.waiting)" }
    if door != .batch, let notice = phone.notices.first { return "se queja: \(notice.reason)" }
    if door != .batch, change != .reopen, organizer.state.tasksDone[id] != nil || organizer.state.blockTasks.values.contains(where: { $0.contains { $0.outcome != nil } }) { return "sigue apuntada como hecha" }
    return nil
}

/// What the bar is saying.
@MainActor func barNotice(_ fixture: OrganizerFixture) -> String { fixture.app.shell.view.notice.stringValue }
