import AppKit
@testable import DesktopComposition
import RoutinesDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// «Tablero» in the composed app: where each task stands, what goes to its origin and what stays here, and that it can all be taken back.
@MainActor func organizerBoardChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    func item(_ id: String, _ title: String, _ priority: Int = 4, due: String? = nil, labels: [String] = []) -> TaskItem {
        TaskItem(origin: .todoist, originID: id, title: title, project: "Tienda", priority: priority, labels: labels, due: due.map { TaskDue(date: $0) }, version: "v1")
    }
    let probe = try OrganizerFixture(root.appendingPathComponent("dia"), tasks: []), day = probe.at(9), days = probe.organizer.calendar
    func key(_ ahead: Int) -> String { RoutineDays.key(days.date(byAdding: .day, value: ahead, to: day)!, days) }
    let fixture = try OrganizerFixture(root, tasks: [item("demo", "Preparar demo", 2), item("exam", "Preparar el examen", 1, due: key(9)), item("quote", "Presupuesto", labels: [TaskLabels.waiting]),
                                                     item("idea", "Aprender Rust", 3, labels: [TaskLabels.someday]), item("call", "Llamar al gestor", due: key(0))])
    let organizer = fixture.organizer, source = fixture.source, screen = organizer.screen, column = screen.column
    defer { organizer.endWarning?.cancel(); organizer.stop() }
    func at(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    at(fixture.at(9))
    guard try fixture.start() else { throw NSError(domain: "organizer did not start", code: 1) }
    organizer.showSlot(fixture.at(9)); organizer.render()
    func id(_ origin: String) -> String { organizer.tasks.items.first { $0.originID == origin }!.id }
    func stands(_ origin: String) -> TaskBucket? { column.listing.buckets[id(origin)] }
    func undo() {
        _ = fixture.app.shell.handleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
            context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
    }
    screen.onView(true); screen.layoutSubtreeIfNeeded()
    try check("board: it takes the place of the day, whole", screen.planner.isHidden && screen.title.isHidden && column.boardShown && column.heading == "Tareas" && column.frame.width > 700 && screen.views.selectedSegment == 1)
    try check("board: each task stands where its origin says", [stands("demo"), stands("call"), stands("exam"), stands("quote"), stands("idea")] == [.next, .next, .dated, .waiting, .someday])

    // «Siguiente» keeps the day: it is when it is due.
    at(fixture.at(9, 1)); column.onPlace(id("exam"), .next, nil)
    try check("board: put among the next ones it keeps its day and nothing is written", stands("exam") == .next && source.items["exam"]?.due?.date == key(9) && organizer.tasks.units.isEmpty && shellNotice(fixture).contains("A Siguiente."))
    undo()
    try check("board: and ⌘Z takes it back", stands("exam") == .dated && organizer.state.placed.isEmpty)
    column.onPlace(id("exam"), .next, nil)

    column.onPlace(id("idea"), .doing, nil)
    try check("board: out of «Algún día» its origin knows", spin { stands("idea") == .doing && source.items["idea"]?.labels == [] })
    undo()
    try check("board: and both go back with one «Deshacer»", spin { source.items["idea"]?.labels == [TaskLabels.someday] && stands("idea") == .someday })

    column.onPlace(id("demo"), .dated, key(1))
    try check("board: a day goes to its origin", spin { source.items["demo"]?.due?.date == key(1) && stands("demo") == .dated })
    column.onPlace(id("demo"), .waiting, nil)
    try check("board: one that waits keeps the day it has ahead", spin { source.items["demo"]?.due?.date == key(1) && source.items["demo"]?.labels == [TaskLabels.waiting] && stands("demo") == .waiting })
    column.onPlace(id("demo"), .next, nil)
    try check("board: and back to the next ones", spin { source.items["demo"]?.labels == [] && stands("demo") == .next })

    // A board without a place for «Esperando» (his), or Recordatorios: it stays here.
    source.labels = false
    column.onEdit(id("call"), [.setDue(nil), .setLabel(TaskLabels.waiting, add: true)])
    try check("board: what its origin cannot say is kept here, and its day with it", stands("call") == .waiting && source.items["call"]?.labels == [] && source.items["call"]?.due?.date == key(0))
    column.onEdit(id("call"), [.setDue(TaskDue(date: key(0), time: "18:00"))])
    try check("board: a new day takes it out of there", spin { stands("call") == .next })
    source.labels = true

    // Worked on: «En curso» from then on, with its time.
    at(fixture.at(9, 30)); organizer.render()
    screen.planner.onDropTask(id("demo"), fixture.at(9, 30)); let left = !organizer.board && column.composing != nil
    organizer.commitComposing(); at(fixture.at(9, 50)); organizer.showBoard(true); screen.layoutSubtreeIfNeeded()
    let row = column.rows[id("demo")]!
    try check("board: making up a block goes to the day", left)
    try check("board: the task in progress leads «En curso» with what is left (\(row.clock))", column.listing.sections[1].items.first?.originID == "demo" && row.clock == "40:00" && row.pauseButton?.title == "Pausar")
    try fixture.render(NSSize(width: 1180, height: 760), to: root.appendingPathComponent("tablero.png"))
    row.pauseButton?.performClick(nil)
    try check("board: paused there, it offers to go on", organizer.openSession?.phase == "paused" && column.rows[id("demo")]?.pauseButton?.title == "Seguir")
    column.rows[id("demo")]?.pauseButton?.performClick(nil)
    try check("board: and it goes on", organizer.openSession?.phase == "running")
    organizer.finishOpen(); at(fixture.at(9, 55)); organizer.render()
    try check("board: the block over, it is still «En curso» with its minutes", organizer.openSession == nil && stands("demo") == .doing && column.context.worked[id("demo")] == 20)
    column.onPlace(id("demo"), .next, nil)
    try check("board: put back, what was worked before does not bring it again", stands("demo") == .next)
    let kept = try JSONDecoder().decode(OrganizerState.self, from: JSONEncoder().encode(organizer.state))
    try check("board: where he put them outlives the app", kept.placed[id("demo")]?.kind == .next && kept.placed[id("exam")]?.kind == .next)

    organizer.navigation(for: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "1", charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18)!)?()
    screen.layoutSubtreeIfNeeded()
    try check("board: ⌘1 is the day again", !organizer.board && !screen.planner.isHidden && column.frame.width == OrganizerScreen.columnWidth && screen.views.selectedSegment == 0)
    spin(timeout: 0.6) { false }; screen.planner.scroll(toHour: 8)
    try fixture.render(NSSize(width: 1180, height: 760), to: root.appendingPathComponent("dia.png"))
}
