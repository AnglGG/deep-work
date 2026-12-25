import AppKit
@testable import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// Tasks and planner actions end to end through the engine, the calendar runtime and the session commands.
@MainActor func organizerActionChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, shell = fixture.app.shell!
    let column = organizer.screen.column, planner = organizer.screen.planner
    let practice = fixture.taskID("t1"), budget = fixture.taskID("t2"), call = fixture.taskID("t3")

    // Drop a task on the calendar → opens block composition with the task checked; «Poner» creates the Google block with undo.
    planner.onDropTask(practice, fixture.at(15))
    try check("Dropping opens composition without writing yet", organizer.composing?.tasks == [practice] && !fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == practice })
    organizer.commitComposing()
    let created = fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == practice }
    try check("Confirming the drop creates a Google block linked to it", created.map {
        $0.title == "Práctica 4 de Danza" && CalendarDates.parse($0.start) == fixture.at(15) && CalendarDates.parse($0.end) == fixture.at(16)
    } ?? false)
    try check("The dropped block shows as the task's block in the planner",
        planner.state.items.contains { $0.kind == .block && $0.taskID == practice && $0.start == fixture.at(15) && $0.editable })
    shell.undoNotice()
    try check("Undo removes the block it created", !fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == practice })

    // Move a task block to another day → the block moves and the task's day follows in its origin.
    planner.onDropTask(practice, fixture.at(9)); organizer.commitComposing()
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

    // ▶ «Hacer ahora» on a row → opens composition from now («Empezar 1 tarea»); ⌘↵ / commit starts the block.
    column.onStart(call)
    try check("▶ on a task opens composition from now with the task checked", organizer.composing?.starts == true && organizer.composing?.tasks == [call])
    organizer.commitComposing()
    let started = fixture.runtime.sessions.snapshot().active
    try check("Confirming ▶ makes its one-hour block from now and starts it", started.map {
        $0.objective == "Llamar al gestor" && $0.targetMs == 60 * 60000 && $0.mode == "timer" && $0.kind == "deep" && $0.calendarSync?.values["plannedEvent"] != nil
    } ?? false && fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == call })
    try check("The started block has the task as its active one", organizer.activeTask == call
        && organizer.runningBlock.map { organizer.state.blockTasks[$0.eventID]?.map(\.taskID) == [call] } == true)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }

    // ▶ on a block → its prepared session with the block's duration and type; the notch takes it from there.
    let shallow = fixture.event("Correo y facturas", fixture.at(15), fixture.at(15, 45))
    fixture.service.events.append(shallow)
    try fixture.runtime.calendar.setKind("shallow", event: shallow)
    organizer.render()
    planner.onStart(shallow.eventID)
    let fromBlock = fixture.runtime.sessions.snapshot().active
    try check("▶ on a block starts its session with the block's duration and type", fromBlock.map {
        $0.targetMs == 45 * 60000 && $0.kind == "shallow" && $0.calendarSync?.values["plannedEvent"] != nil
    } ?? false)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    // ▶ on a block already under way → the session lasts until the block's end, not its whole length.
    let clockNow = Date(timeIntervalSince1970: fixture.clock.now / 1000)
    let underway = fixture.event("Ordenar el almacén", clockNow.addingTimeInterval(-90 * 60), clockNow.addingTimeInterval(30 * 60))
    fixture.service.events.append(underway)
    organizer.render()
    planner.onStart(underway.eventID)
    try check("▶ on a block under way lasts until the block's end", fixture.runtime.sessions.snapshot().active?.targetMs == 30 * 60000)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    fixture.service.events.removeAll { $0.eventID == underway.eventID }
    let planned = try fixture.runtime.calendar.create(title: "Revisar presupuesto", start: CalendarDates.text(fixture.at(16)), end: CalendarDates.text(fixture.at(16, 50)),
        kind: "deep", url: OrganizerPlan.blockURL(taskID: budget))
    organizer.render()
    planner.onStart(planned.eventID)
    let fromPlanned = fixture.runtime.sessions.snapshot().active
    try check("▶ on a task's block keeps the block's plan and the task link", fromPlanned.map {
        $0.targetMs == 50 * 60000 && $0.calendarSync?.values["plannedEvent"] != nil && organizer.state.sessionTasks[$0.id] == budget } ?? false)
    // Resizing the running session's block keeps the new hours (the block is drawn from the session's plan).
    func plannedEnd() -> String? {
        guard let raw = fixture.runtime.sessions.snapshot().active?.calendarSync?.values["plannedEvent"],
              let data = try? JSONEncoder().encode(raw) else { return nil }
        return (try? JSONDecoder().decode(CalendarEvent.self, from: data))?.end
    }
    func drawnEnd() -> Date? { OrganizerPlan.items(organizer.reading, now: fixture.at(16, 5)).first { $0.id == planned.eventID }?.end }
    // As in the app: the session keeps the event under another calendar key; the block still matches it by event id.
    var stored = planned; stored.externalID = planned.eventID + "@google.com"
    try fixture.runtime.calendar.associate(sessionID: fromPlanned!.id, with: stored, expectedPlanKey: planned.planKey)
    planner.onChangeBlock(planned.eventID, fixture.at(16), fixture.at(17, 15))
    try check("Resizing the running session's block moves its plan, so it stays at the new end",
              plannedEnd() == CalendarDates.text(fixture.at(17, 15)) && drawnEnd() == fixture.at(17, 15)
              && shell.view.notice.stringValue == "Bloque movido.")
    shell.undoNotice()
    try check("Undo puts the block and the session's plan back", plannedEnd() == CalendarDates.text(fixture.at(16, 50)) && drawnEnd() == fixture.at(16, 50))
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    // Finished, the block is still drawn from the session's plan: resizing it must keep the new hours too.
    organizer.render()
    func finishedEnd() -> String? {
        guard let raw = fixture.runtime.sessions.records().first(where: { $0.id == fromPlanned!.id })?.calendarSync?.values["plannedEvent"],
              let data = try? JSONEncoder().encode(raw) else { return nil }
        return (try? JSONDecoder().decode(CalendarEvent.self, from: data))?.end
    }
    planner.onChangeBlock(planned.eventID, fixture.at(16), fixture.at(17, 15))
    try check("Resizing a finished session's block keeps the new hours", finishedEnd() == CalendarDates.text(fixture.at(17, 15)) && drawnEnd() == fixture.at(17, 15))
    shell.undoNotice()
    try check("Undo puts a finished session's plan back", finishedEnd() == CalendarDates.text(fixture.at(16, 50)) && drawnEnd() == fixture.at(16, 50))
    fixture.service.events.removeAll { $0.eventID == planned.eventID }
    organizer.render()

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

    // A new task and the row actions: create in the default origin, move to today, delete — each with undo.
    organizer.createFromColumn(title: "Comprar regalo", due: nil)
    spin { fixture.source.items.values.contains { $0.title == "Comprar regalo" } && organizer.tasks.items.contains { $0.title == "Comprar regalo" } && shell.view.notice.stringValue == "«Comprar regalo» creada en Todoist." }
    try check("A new task is created in the origin without a day, with undo",
        fixture.source.items.values.contains { $0.title == "Comprar regalo" && $0.due == nil }
        && shell.undoAction != nil && shell.view.notice.stringValue == "«Comprar regalo» creada en Todoist.")
    let gift = organizer.tasks.items.first { $0.title == "Comprar regalo" }!
    column.onEdit(gift.id, [.setDue(TaskDue(date: OrganizerFixture.day(fixture.today, 0)))])
    // The notice comes with the engine's answer, after the origin's write: wait for both.
    spin { fixture.source.items[gift.originID]?.due?.date == OrganizerFixture.day(fixture.today, 0) && shell.view.notice.stringValue == "Para hoy en Todoist." }
    try check("«Para hoy» writes the day and says so", fixture.source.items[gift.originID]?.due?.date == OrganizerFixture.day(fixture.today, 0)
        && shell.view.notice.stringValue == "Para hoy en Todoist.")
    shell.undoNotice()
    try check("Undoing it takes the date off again", spin { fixture.source.items[gift.originID].map { $0.due == nil } == true })
    spin { organizer.tasks.item(id: gift.id)?.due == nil }
    // A date taken off comes back as it was, its hour included; one the origin refuses never leaves.
    column.onEdit(call, [.setDue(nil)])
    spin { fixture.source.items["t3"]?.due == nil && shell.undoAction != nil && organizer.tasks.item(id: call)?.due == nil }
    shell.undoNotice()
    try check("Undoing «Quitar fecha» brings back the day and its hour", spin { fixture.source.items["t3"]?.due == TaskDue(date: OrganizerFixture.day(fixture.today), time: "17:30") })
    fixture.source.rejected = ["t3"]
    column.onEdit(call, [.setDue(TaskDue(date: OrganizerFixture.day(fixture.today, 1)))])
    spin { column.states[call] != nil }
    try check("A refused date stays as it was and its row says so", column.states[call] == .failed("No se guardó en Todoist.")
        && organizer.tasks.item(id: call)?.due?.time == "17:30")
    fixture.source.rejected = []
    try check("Refused, its «Deshacer» is taken back: there is nothing to undo", shell.undoAction == nil && shell.view.notice.stringValue.isEmpty)
    // ⌘Z before the origin answers undoes this gesture, not the one before.
    column.onEdit(gift.id, [.setTitle("Comprar regalo de Ana")])
    shell.undoNotice()
    try check("⌘Z at once undoes it", spin { fixture.source.items[gift.originID]?.title == "Comprar regalo" && organizer.tasks.units.last?.status == .undone }
        && organizer.tasks.item(id: gift.id)?.title == "Comprar regalo")
    // Without connection the day chosen shows at once and stays, its row saying it is still to be saved; then it goes out.
    let sunday = TaskDue(date: OrganizerFixture.day(fixture.today, 2))
    fixture.source.offline = ["t3"]
    column.onEdit(call, [.setDue(sunday)])
    spin(timeout: 1) { organizer.tasks.item(id: call)?.due == sunday }
    try check("A new date shows before its origin answers", organizer.tasks.item(id: call)?.due == sunday && fixture.source.items["t3"]?.due != sunday)
    spin { column.states[call] == .pending }
    try check("Offline it stays, «Pendiente de guardar»", column.states[call] == .pending && organizer.tasks.item(id: call)?.due == sunday)
    fixture.source.offline = []
    Task { await organizer.refresh() }
    try check("Back online it is written and nothing is pending", spin { fixture.source.items["t3"]?.due == sunday && column.states[call] != .pending }
        && organizer.tasks.item(id: call)?.due == sunday)
    column.onEdit(call, [.setDue(TaskDue(date: OrganizerFixture.day(fixture.today), time: "17:30"))])
    spin { fixture.source.items["t3"]?.due?.time == "17:30" }
    column.onEdit(gift.id, [.delete])
    spin { fixture.source.items[gift.originID] == nil && shell.view.notice.stringValue == "Eliminada en Todoist." }
    try check("«Eliminar» deletes it in the origin with undo", fixture.source.items[gift.originID] == nil
        && shell.undoAction != nil && shell.view.notice.stringValue == "Eliminada en Todoist.")
    shell.undoNotice()
    spin { fixture.source.items.values.contains { $0.title == "Comprar regalo" } }
    try check("Undo brings the deleted task back", fixture.source.items.values.contains { $0.title == "Comprar regalo" })
    if let back = fixture.source.items.first(where: { $0.value.title == "Comprar regalo" })?.key { fixture.source.items[back] = nil }

    // Per-item error: a rejected write marks only that row; others keep working.
    fixture.source.rejected = ["t3"]
    column.onEdit(call, [.setTitle("Llamar al gestor hoy")])
    column.onEdit(budget, [.setTitle("Revisar presupuesto ya")])
    spin { organizer.tasks.rowStates(since: fixture.today)[call] != nil && fixture.source.items["t2"]?.title == "Revisar presupuesto ya" }
    try check("A rejected write fails only its row", column.states[call] == .failed("No se guardó en Todoist.")
        && column.states[budget] == nil && fixture.source.items["t2"]?.title == "Revisar presupuesto ya")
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


    // Refresh on window focus (and every interval while running).
    let pulls = fixture.source.pulls
    NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil) // the harness watches NSApp activations; this only simulates one for the organizer
    spin { fixture.source.pulls > pulls && !organizer.refreshing }
    try check("Returning to the app refreshes the tasks", fixture.source.pulls > pulls)
    fixture.source.failPull = true
    spin { !organizer.refreshing }
    Task { await organizer.refresh() }
    spin { !organizer.refreshing && organizer.screen.barNotice == .error("Todoist: 1 error") }
    try check("An origin that fails to refresh says so in the bar's notice and per origin without stopping the rest",
        organizer.screen.barNotice == .error("Todoist: 1 error") && organizer.screen.notice.title == "Todoist: 1 error · Ver" && !organizer.screen.notice.isHidden
        && organizer.screen.detail.contains("Todoist: no se pudo actualizar: sin conexión") && organizer.screen.detail.contains("Notion: sin configurar"))
    organizer.stop()
}
