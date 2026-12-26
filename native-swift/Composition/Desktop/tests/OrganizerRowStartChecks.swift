import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// A row prepares a block or adds the task to the one already running, including a paused one.
@MainActor func organizerRowStartChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root)
    try check("Row start fixture starts", try fixture.start())
    let organizer = fixture.organizer, column = organizer.screen.column, planner = organizer.screen.planner
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3"), budget = fixture.taskID("t2")
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }

    organizer.render()
    try check("With no session ▶ is «Preparar bloque» (its block from now)", !column.context.switching
        && column.rows[call].map { if case .play = $0.playButton.kind { $0.playButton.toolTip?.hasPrefix("Preparar bloque") == true } else { false } } == true)

    // A block of a task, started by dropping it on the hour and confirming: its session runs with that task active.
    setClock(fixture.at(14)); planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing()
    setClock(fixture.at(14, 10)); organizer.render()
    guard let session = organizer.openSession, let block = organizer.runningBlock else { try check("A block session runs", false); return }
    let records = fixture.runtime.sessions.records().count
    try check("While a block runs, a row's ▶ reads «Cambiar a esta tarea» (⇄, not a second ▶)", column.context.switching
        && column.rows[call].map { row in
            if case .switchTask = row.playButton.kind { row.playButton.toolTip?.hasPrefix("Cambiar a esta tarea") == true
                && row.playButton.accessibilityLabel()?.hasPrefix("Cambiar a «") == true } else { false } } == true)
    for dark in [false, true] {
        fixture.app.shell.view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        column.showHover(call); column.layoutSubtreeIfNeeded()
        try fixture.render(NSSize(width: 1280, height: 760), to: root.appendingPathComponent("row-switch-\(dark ? "dark" : "light").png"))
    }
    column.showHover(nil)

    column.rows[call]!.playButton.performClick(nil)
    try check("▶ switches the running block's active task: same session, no offer, no new record",
        organizer.openSession?.id == session.id && organizer.activeTask == call && fixture.app.shell.view.undoButton.title != "Terminar y cambiar"
            && fixture.runtime.sessions.records().count == records
            && organizer.state.blockTasks[block.eventID]?.contains { $0.taskID == call } == true
            && column.context.activeID == call)

    // Paused: ▶ resumes the block on the new task.
    try fixture.runtime.commands.pause()
    organizer.render()
    column.rows[budget]!.start()
    try check("With the block paused, ▶ resumes it on that task", organizer.openSession?.id == session.id
        && organizer.openSession?.phase == "running" && organizer.activeTask == budget)

    // The production notch path keeps the session alive, even across a pause.
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in },
                                     watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: organizer,
        now: { Date(timeIntervalSince1970: fixture.clock.now / 1000) })
    setClock(fixture.at(14, 14))
    surface.events.switchTask?(practice)
    try check("Notch changes task within the session", organizer.activeTask == practice && organizer.openSession?.id == session.id)
    setClock(fixture.at(14, 16))
    try fixture.runtime.commands.pause()
    setClock(fixture.at(14, 19))
    surface.events.switchTask?(budget)
    try check("Returning through the notch resumes without completing either task", organizer.activeTask == budget
        && organizer.openSession?.phase == "running" && organizer.openSession?.id == session.id
        && fixture.runtime.sessions.records().count == records && fixture.source.writes.isEmpty && !fixture.window.window.isVisible)
    let split = organizer.taskTimes(in: DateInterval(start: fixture.at(14, 10), end: fixture.at(14, 19)))
    try check("Notch task switches split six minutes of work and exclude the three paused minutes",
        split.tasks[budget]?.seconds == 240 && split.tasks[practice]?.seconds == 120 && split.focus == 360)
    notch.stop()

    // After finishing the block a row prepares a new one.
    try fixture.runtime.commands.finish()
    if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    organizer.render()
    try check("After the block the row prepares a new block again", !column.context.switching)
    try check("A block ended before its hour gives its pending tasks back to the bandeja at once",
        column.rows[call] != nil && !column.context.planned.contains(call))
    let ideas = fixture.taskID("t5")
    organizer.mode = .week
    organizer.render()
    column.rows[ideas]!.start()
    try check("With no session ▶ opens composition from now with the task checked",
        organizer.mode == .day && organizer.composing?.starts == true && organizer.composing?.tasks == [ideas])
    fixture.service.rejectedCreates = ["Bloque de trabajo"]
    organizer.commitComposing()
    try check("Refusing the calendar write keeps the draft intact and starts nothing",
        organizer.composing?.tasks == [ideas] && organizer.openSession == nil)
    fixture.service.rejectedCreates = []
    organizer.commitComposing()
    try check("Confirming ▶ starts a session for the task",
        organizer.openSession?.objective == "Bloque de trabajo" && organizer.activeTask == ideas
            && organizer.runningBlock.map(organizer.checklist) == [ideas])
    try fixture.runtime.commands.finish()
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    setClock(fixture.at(17))
    var segment = fixture.event("Tramo", fixture.at(17), fixture.at(18), url: OrganizerPlan.blockURL(taskID: budget))
    segment.notes = "deepwork-session:record"
    fixture.service.events.append(segment)
    organizer.createBlock(title: "Cierre", start: fixture.at(17), end: fixture.at(18), tasks: [call, budget])
    organizer.render()
    let count = fixture.service.events.count
    setClock(fixture.at(17, 34)); organizer.render()
    organizer.startTask(budget, minutes: nil)
    try check("A second task in the current scheduled block reuses it without a separate timer or draft",
        organizer.openSession?.objective == "Cierre" && organizer.activeTask == budget && organizer.composing == nil
            && fixture.service.events.count == count && organizer.runningBlock.map(organizer.checklist) == [call, budget])
    setClock(fixture.at(17, 46))
    let extra = fixture.event("Preparar muestras", fixture.at(18), fixture.at(18, 15))
    let meeting = fixture.event("Revisión", fixture.at(19), fixture.at(20), guests: true)
    fixture.service.events += [extra, meeting]
    organizer.render()
    let action = planner.taskTransfer(extra.eventID), runningID = organizer.openSession?.id
    try check("An invitation cannot become a task", planner.taskTransfer(meeting.eventID) == nil)
    action?.run(); action?.run()
    try check("Moving a slot once keeps the same session and focus", spin {
        !fixture.service.events.contains { $0.eventID == extra.eventID }
    } && organizer.openSession?.id == runningID && organizer.activeTask == budget
        && organizer.runningBlock.map(organizer.checklist)?.count == 3
        && organizer.tasks.items.filter { $0.title == extra.title }.count == 1)
    planner.scroll(toHour: 16.5)
    if let key = organizer.runningBlock?.eventID, let view = planner.grid.itemViews[key] {
        try snapshot(view, root.appendingPathComponent("late-start.png"))
    }
    fixture.app.shell.undoLast()
    try check("Undo restores the slot and the original checklist", spin {
        fixture.service.events.contains { $0.title == extra.title } && organizer.runningBlock.map(organizer.checklist) == [call, budget]
            && !organizer.tasks.items.contains { $0.title == extra.title }
    })
    if let key = organizer.runningBlock?.eventID {
        planner.onPause(key)
        setClock(fixture.at(17, 51)); organizer.render()
        guard let pausedView = planner.grid.itemViews[key], let timer = pausedView.countdown else {
            try check("The paused block shows its clock", false); return
        }
        timer.now = fixture.at(17, 51).addingTimeInterval(32)
        try check("The pause clock counts up while the work timer stays frozen", timer.text == "05:32")
        try snapshot(pausedView, root.appendingPathComponent("paused.png"))
        planner.onPause(key)
        setClock(fixture.at(17, 56)); organizer.render()
        if let resumed = planner.grid.itemViews[key] {
            try check("Resuming keeps the break out of the measured work", resumed.item.start == fixture.at(17, 51) && planner.state.items.contains { $0.kind == .event && $0.pauseOwner == key && $0.end.timeIntervalSince($0.start) == 300 } && resumed.item.realMinutes == 17)
            try snapshot(resumed, root.appendingPathComponent("resumed.png"))
        }
    }
    let refused = fixture.event("Otra muestra", fixture.at(20), fixture.at(20, 15))
    fixture.service.events.append(refused); organizer.render()
    fixture.source.refusesCreates = true
    let retry = planner.taskTransfer(refused.eventID)
    retry?.run()
    try check("A refused creation keeps the original slot and checklist", retry != nil && spin {
        !organizer.transferringBlocks.contains(refused.eventID)
    } && fixture.service.events.contains(refused) && organizer.runningBlock.map(organizer.checklist) == [call, budget])
    fixture.source.refusesCreates = false
    let linkedSlot = fixture.event("Ideas", fixture.at(21), fixture.at(21, 15), url: OrganizerPlan.blockURL(taskID: ideas))
    fixture.service.events.append(linkedSlot); organizer.render()
    fixture.service.fails = true
    let moveLinked = planner.taskTransfer(linkedSlot.eventID)
    moveLinked?.run()
    try check("A calendar refusal leaves the linked task in its original slot only", moveLinked != nil && spin {
        !organizer.transferringBlocks.contains(linkedSlot.eventID)
    } && fixture.service.events.contains(linkedSlot) && organizer.runningBlock.map(organizer.checklist) == [call, budget])
    fixture.service.fails = false
    try fixture.runtime.commands.finish()
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    setClock(fixture.at(18))
    organizer.createBlock(title: "Escribir", start: fixture.at(18), end: fixture.at(18, 30), taskID: ideas)
    organizer.startTask(ideas, minutes: nil)
    guard let writing = organizer.runningBlock else { try check("Writing block starts", false); return }
    organizer.removeFromBlock(writing.eventID, ideas)
    setClock(fixture.at(18, 15))
    try fixture.runtime.commands.finish(); organizer.sessionChanged()
    try check("An unassigned task stays open and isn't offered for completion on finish",
        organizer.tasks.item(id: ideas)?.completed == false && fixture.app.shell.view.undoButton.title != "Marcar hecha")
    if organizer.openSession != nil { try fixture.runtime.commands.finish() }

    setClock(fixture.at(19))
    fixture.service.createsShown = true; fixture.service.refusesShown = true
    organizer.startTask(ideas, minutes: nil); organizer.startTask(call, minutes: nil)
    organizer.commitComposing()
    guard let running = organizer.openSession, let shown = organizer.runningBlock else {
        try check("The block starts while the calendar confirms it", false); return
    }
    try check("The calendar rejects the provisional event", spin {
        organizer.blockWrites[shown.eventID] == nil && !fixture.service.events.contains { $0.eventID == shown.eventID }
    })
    organizer.render()
    try check("A late refusal keeps the local block and the full checklist without offering calendar edits",
        organizer.runningBlock?.ownedEditable == false && organizer.runningBlock.map(organizer.checklist) == [ideas, call])
    organizer.startTask(call, minutes: nil)
    try check("Switching tasks after a late refusal stays in that session",
        organizer.openSession?.id == running.id && organizer.activeTask == call && organizer.composing == nil)
    try check("Row start fixture stays hidden", !fixture.window.window.isVisible)
}
