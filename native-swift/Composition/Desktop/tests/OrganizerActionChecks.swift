import AppKit
@testable import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell
@testable import SessionUI

/// Tasks and planner actions end to end through the engine, the calendar runtime and the session commands.
@MainActor func organizerActionChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, shell = fixture.app.shell!
    let column = organizer.screen.column, planner = organizer.screen.planner
    let practice = fixture.taskID("t1"), budget = fixture.taskID("t2"), call = fixture.taskID("t3")

    // Drop a task on the calendar → a Google block linked to the task, with undo.
    planner.onDropTask(practice, fixture.at(15))
    let created = fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == practice }
    try check("Dropping a task creates a Google block linked to it for its estimate", created.map {
        $0.title == "Práctica 4 de Redes" && CalendarDates.parse($0.start) == fixture.at(15) && CalendarDates.parse($0.end) == fixture.at(17)
    } ?? false)
    try check("The dropped block shows as the task's block in the planner",
        planner.state.items.contains { $0.kind == .block && $0.taskID == practice && $0.start == fixture.at(15) && $0.editable })
    shell.undoNotice()
    try check("Undo removes the block it created", !fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == practice })

    // Move a task block to another day → the block moves and the task's day follows in its origin.
    planner.onDropTask(practice, fixture.at(9))
    let block = fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == practice }!
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: fixture.at(10))!
    planner.onChangeBlock(block.eventID, tomorrow, tomorrow.addingTimeInterval(5400))
    spin { fixture.source.items["t1"]?.due?.date == OrganizerFixture.day(fixture.today, 1) }
    try check("Moving a task block to another day moves the block and the task's day", fixture.service.events.contains {
        $0.eventID == block.eventID && CalendarDates.parse($0.start) == tomorrow
    } && fixture.source.items["t1"]?.due?.date == OrganizerFixture.day(fixture.today, 1))
    planner.onChangeBlock(block.eventID, tomorrow.addingTimeInterval(1800), tomorrow.addingTimeInterval(5400))
    try check("Resizing a block within its day only changes the block", fixture.service.events.contains {
        $0.eventID == block.eventID && CalendarDates.parse($0.start) == tomorrow.addingTimeInterval(1800)
    } && fixture.source.writes.filter { if case .setDue = $0.change { true } else { false } }.count == 1)

    // ▶ on a row → the existing timer with the task's minutes and type, linked to the task.
    column.onStart(call, nil, false)
    let started = fixture.runtime.sessions.snapshot().active
    try check("▶ on a task starts the timer with its estimate", started.map { $0.objective == "Llamar al gestor" && $0.targetMs == 30 * 60000 && $0.mode == "timer" && $0.kind == "deep" } ?? false)
    try check("The started session is linked to its task in the organizer state", started.map { organizer.state.sessionTasks[$0.id] == call } ?? false)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }

    // ▶ on a block → its prepared session with the block's duration; ⌥ opens the session panel instead.
    let shallow = fixture.event("Correo y facturas", fixture.at(15), fixture.at(15, 45))
    fixture.service.events.append(shallow)
    try fixture.runtime.calendar.setKind("shallow", event: shallow)
    organizer.render()
    planner.onOpenSession(shallow.eventID)
    try check("⌥▶ opens the session panel prepared, without starting", fixture.runtime.sessions.snapshot().active == nil
        && shell.destination == .session && fixture.app.session.objective.stringValue == "Correo y facturas")
    shell.navigate(.calendar)
    planner.onStart(shallow.eventID)
    let fromBlock = fixture.runtime.sessions.snapshot().active
    try check("▶ on a block starts its session with the block's duration and type", fromBlock.map {
        $0.targetMs == 45 * 60000 && $0.kind == "shallow" && $0.calendarSync?.values["plannedEvent"] != nil
    } ?? false)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }

    // ⌥▶ keeps what it prepared until the session starts from the panel, even across a calendar refresh.
    column.onStart(call, nil, true)
    fixture.app.refreshCalendar()
    try check("⌥▶ on a task opens the panel with its title and minutes, without starting", fixture.runtime.sessions.snapshot().active == nil
        && shell.destination == .session && fixture.app.session.objective.stringValue == "Llamar al gestor")
    fixture.app.session.beginSession()
    let optioned = fixture.runtime.sessions.snapshot().active
    try check("Starting after ⌥▶ on a task keeps its minutes and links the session to the task", optioned.map {
        $0.objective == "Llamar al gestor" && $0.targetMs == 30 * 60000 && organizer.state.sessionTasks[$0.id] == call } ?? false
        && organizer.pendingStart == nil)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    shell.navigate(.calendar)
    let planned = try fixture.runtime.calendar.create(title: "Revisar presupuesto", start: CalendarDates.text(fixture.at(16)), end: CalendarDates.text(fixture.at(16, 50)),
        kind: "deep", url: OrganizerPlan.blockURL(taskID: budget))
    organizer.render()
    planner.onOpenSession(planned.eventID)
    fixture.app.refreshCalendar()
    fixture.app.session.beginSession()
    let fromPrepared = fixture.runtime.sessions.snapshot().active
    try check("Starting after ⌥▶ on a task's block keeps the block's plan and the task link", fromPrepared.map {
        $0.targetMs == 50 * 60000 && $0.calendarSync?.values["plannedEvent"] != nil && organizer.state.sessionTasks[$0.id] == budget } ?? false)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    fixture.service.events.removeAll { $0.eventID == planned.eventID }
    shell.navigate(.calendar); organizer.render()

    // Complete → one engine write to the origin, with undo through the engine.
    column.onComplete(budget)
    spin { fixture.source.items["t2"]?.completed == true && organizer.tasks.item(id: budget)?.completed == true }
    try check("Completing writes to the origin through the engine", fixture.source.items["t2"]?.completed == true
        && fixture.source.writes.last.map { $0.change == .complete && $0.originID == "t2" } == true)
    try check("Completing offers undo with the shell notice", shell.undoAction != nil && shell.view.notice.stringValue == "Hecha en Todoist.")
    shell.undoNotice()
    spin { fixture.source.items["t2"]?.completed == false }
    try check("Undo reverts the completion in the origin", fixture.source.items["t2"]?.completed == false
        && fixture.source.writes.last?.change == .uncomplete)

    // Per-item error: a rejected write marks only that row; others keep working.
    fixture.source.rejected = ["t3"]
    column.onEdit(call, [.setTitle("Llamar al gestor hoy")])
    column.onEdit(budget, [.setEstimate(45)])
    spin { organizer.tasks.rowStates(since: fixture.today)[call] != nil && fixture.source.items["t2"]?.estimateMinutes == 45 }
    try check("A rejected write fails only its row", column.states[call] == .failed("No se guardó en Todoist.")
        && column.states[budget] == nil && fixture.source.items["t2"]?.estimateMinutes == 45)
    fixture.source.rejected = []

    // Conflict: the origin changed the same field → «Quedarme con esta» sends Deep Work's value again.
    fixture.source.items["t4"]?.title = "Preparar demo (Ana)"; fixture.source.items["t4"]?.version = "v9"
    let demo = fixture.taskID("t4")
    column.onEdit(demo, [.setTitle("Preparar demo final")])
    spin { column.states[demo] == .conflict }
    try check("A field changed in the origin shows a conflict and is not overwritten", column.states[demo] == .conflict
        && fixture.source.items["t4"]?.title == "Preparar demo (Ana)")
    column.onKeepMine(demo)
    spin { fixture.source.items["t4"]?.title == "Preparar demo final" }
    try check("«Quedarme con esta» writes Deep Work's value through the engine", fixture.source.items["t4"]?.title == "Preparar demo final")

    // Routine toggle with undo.
    let leer = planner.state.items.first { $0.kind == .routine && $0.title == "Leer" }!
    planner.onToggleRoutine(leer.id)
    try check("Toggling a routine marks it done in RoutinesDomain", planner.state.items.first { $0.id == leer.id }?.done == true)
    shell.undoNotice()
    try check("Routine toggle has undo", planner.state.items.first { $0.id == leer.id }?.done == false)

    // Refresh on window focus (and every interval while running).
    let pulls = fixture.source.pulls
    NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil) // the harness watches NSApp activations; this only simulates one for the organizer
    spin { fixture.source.pulls > pulls && !organizer.refreshing }
    try check("Returning to the app refreshes the tasks", fixture.source.pulls > pulls)
    fixture.source.failPull = true
    spin { !organizer.refreshing }
    Task { await organizer.refresh() }
    spin { !organizer.refreshing && organizer.screen.status.title == "Revisar" }
    try check("An origin that fails to refresh says so per origin without stopping the rest", organizer.screen.status.title == "Revisar"
        && organizer.screen.detail.stringValue.contains("Todoist: no se pudo actualizar") && organizer.screen.detail.stringValue.contains("Notion: sin configurar"))
    organizer.stop()
}
