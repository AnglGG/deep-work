import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// Deadlines as marks, the one-hour drop and blocks holding several tasks, end to end through the fakes. The fixture
/// clock is Saturday 14:00.
@MainActor func organizerDayPlanChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try check("A task dropped on a free hour makes a one-hour block", OrganizerDrop.blockMinutes == 60)
    try reviewChecks(root.appendingPathComponent("review"), check)
    try sharedBlockChecks(root.appendingPathComponent("shared"), check)
}

@MainActor private func reviewChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let now = Date(timeIntervalSince1970: Clock().now / 1000)
    let key = OrganizerFixture.day(now)
    let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: 1, to: now)!)!
    let fixture = try OrganizerFixture(root, tasks: [
        TaskItem(origin: .todoist, originID: "t1", title: "Práctica 4 de Danza", project: "Universidad", due: TaskDue(date: key), estimateMinutes: 120, version: "v1"),
        TaskItem(origin: .todoist, originID: "t2", title: "Revisar presupuesto", project: "Tienda", due: TaskDue(date: OrganizerFixture.day(now, -3)), estimateMinutes: 30, version: "v1"),
        TaskItem(origin: .todoist, originID: "t6", title: "Contestar a Lucía", due: TaskDue(date: OrganizerFixture.day(now, -1)), version: "v1"),
        TaskItem(origin: .todoist, originID: "t7", title: "Idea vieja", due: TaskDue(date: OrganizerFixture.day(now, -2)), version: "v1"),
        TaskItem(origin: .todoist, originID: "t8", title: "Tarea hija", due: TaskDue(date: OrganizerFixture.day(now, -1)), parentOriginID: "t1", version: "v1"),
        TaskItem(origin: .todoist, originID: "d1", title: "Entrega P2 Danza", project: "📅 Fechas fijas del curso",
                 due: TaskDue(date: OrganizerFixture.day(now, 1), time: "12:00"), estimateMinutes: 240, version: "v1"),
        TaskItem(origin: .todoist, originID: "d2", title: "Trabajo Zoo", labels: ["Entrega"], due: TaskDue(date: OrganizerFixture.day(now, 3)), version: "v1"),
    ])
    _ = try fixture.start()
    let organizer = fixture.organizer, planner = organizer.screen.planner
    let d1 = fixture.taskID("d1"), d2 = fixture.taskID("d2"), t6 = fixture.taskID("t6")
    organizer.render()

    let draft = planner.previewDrop?(fixture.taskID("t1"), fixture.at(16), nil)
    let fallback = planner.previewDrop?(t6, fixture.at(16), nil)
    try check("The drop previews one hour whatever the task, «Montar bloque» on a free hour",
        draft?.end == fixture.at(17) && fallback?.end == fixture.at(17) && draft?.action == "Montar bloque")
    try check("Deadlines are not tasks of the column nor of the day's capacity",
        !organizer.workTasks.contains { $0.id == d1 || $0.id == d2 } && organizer.workTasks.count == 5)
    let marks = organizer.deadlineMarks(DateInterval(start: fixture.today, duration: 5 * 86400))
    try check("Deadlines are marks at their hour (23:59 without one)",
        marks.first { $0.id == d1 }?.at == noon
            && marks.first { $0.id == d2 }.map { Calendar.current.component(.hour, from: $0.at) == 23 } == true)

    let origin = organizer.anchor, originalMode = organizer.mode
    planner.onOpenTask(d1)
    let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: fixture.window.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
    try check("A deadline outside the task column goes to its exact time, and Escape restores the range",
        organizer.mode == .day && organizer.anchor == noon && fixture.app.shell.view.keyFirst(esc)
            && organizer.anchor == origin && organizer.mode == originalMode && !fixture.app.shell.view.keyFirst(esc))

    // Dropping a task opens block composition without writing yet; «Poner» creates the block and «Deshacer» takes it back.
    let practice = fixture.taskID("t1")
    planner.onDropTask(practice, fixture.at(19))
    try check("Dropping opens composition without writing to Google yet", organizer.composing?.tasks == [practice] && !fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == practice })
    organizer.commitComposing()
    try check("Confirming the drop creates the block", fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == practice && CalendarDates.parse($0.end) == fixture.at(20) })
    let dropped = root.appendingPathComponent("soltar-sin-dialogo.png")
    try snapshot(fixture.app.shell.view, dropped)
    planner.onDropTask(practice, fixture.at(9).addingTimeInterval(86400)); organizer.commitComposing()
    try check("A second drop + confirm makes a second block", fixture.service.events.filter { OrganizerPlan.taskID(url: $0.url) == practice }.count == 2)
    fixture.app.shell.undoNotice()
    try check("«Deshacer» removes the block just made",
        spin { fixture.service.events.filter { OrganizerPlan.taskID(url: $0.url) == practice }.count == 1 })
}

@MainActor private func sharedBlockChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3")
    organizer.createBlock(title: "Trabajo con IA", start: fixture.at(15), end: fixture.at(19), taskID: practice)
    let block = fixture.service.events.first { $0.title == "Trabajo con IA" }!.eventID
    organizer.render()

    planner.onDropTaskInBlock(call, block)
    try check("Dropping a task on a block adds it to the block's checklist at once, after the block's own task (no dialog, no minutes)",
        organizer.state.blockTasks[block] == [BlockTask(taskID: practice, minutes: 0), BlockTask(taskID: call, minutes: 0)])
    // «Trabajo con IA» does not name the task it was made for, so that task is a row like the others (matched by id).
    try check("The block shows its tasks inside it, by title, each once",
        planner.state.items.first { $0.id == block }?.subtitle == "Práctica 4 de Danza · Llamar al gestor"
            && planner.state.items.first { $0.id == block }?.parts.map(\.id) == [practice, call])
    shell.undoNotice()
    try check("Undo leaves only the original task inside the block", organizer.state.blockTasks[block]?.map(\.taskID) == [practice])
    planner.onDropTaskInBlock(call, block)
    planner.onDropTaskInBlock(call, block)
    try check("A task already in the block is not added twice", organizer.state.blockTasks[block]?.count == 2)

    try check("The card lists the block's tasks, not closable before it starts", organizer.blockDetail(block).map {
        $0.blockTasks.map(\.id) == [practice, call] && $0.blockTasks.map(\.title) == ["Práctica 4 de Danza", "Llamar al gestor"] && !$0.closable } ?? false)

    // After the block: each task has one check (done completes it in its origin; pressed again, it reopens).
    fixture.clock.now = fixture.at(19, 30).timeIntervalSince1970 * 1000
    organizer.render()
    try check("Closing shows where completion writes and leaves the other outcomes local",
        organizer.blockDetail(block)?.blockTasks.first?.completionTitle == "Completar en Todoist")
    try check("Once started, the block's tasks can be closed", organizer.blockDetail(block)?.closable == true)
    planner.onBlockTaskOutcome(block, call, .complete)
    try check("The check completes the task in its origin and the block keeps it done; the other stays open",
        spin { fixture.source.items["t3"]?.completed == true } && fixture.source.items["t1"]?.completed != true
        && organizer.state.blockTasks[block]?.map(\.outcome) == [nil, "complete"]
        && organizer.blockDetail(block)?.blockTasks.map(\.outcome) == [nil, .complete])

    // No capacity limit: any number of tasks join the checklist.
    let demo = fixture.taskID("t4"), budget = fixture.taskID("t2")
    planner.onDropTaskInBlock(demo, block)
    planner.onDropTaskInBlock(budget, block)
    try check("A block takes every task dropped on it, without a «lleno» refusal", organizer.state.blockTasks[block]?.map(\.taskID) == [practice, call, demo, budget]
        && organizer.state.blockTasks[block]?.allSatisfy { $0.minutes == 0 } == true)
}
