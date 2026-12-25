import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// ▶ on a column row. Before: it always started a session (with one open, the «Terminar y cambiar» offer). Now, with
/// a block's session open it switches that block's active task (no second session, a paused one resumes) and reads
/// «Cambiar a esta tarea»; with no session it starts one as before. Renders in light and dark go to the run directory.
@MainActor func organizerRowStartChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root)
    try check("Row start fixture starts", try fixture.start())
    let organizer = fixture.organizer, column = organizer.screen.column, planner = organizer.screen.planner
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3"), budget = fixture.taskID("t2")
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }

    organizer.render()
    try check("With no session ▶ is «Hacer ahora» (its block from now)", !column.context.switching
        && column.rows[call].map { if case .play = $0.playButton.kind { $0.playButton.toolTip?.hasPrefix("Hacer ahora") == true } else { false } } == true)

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

    // No session: ▶ starts one, as before.
    try fixture.runtime.commands.finish()
    if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    organizer.render()
    try check("After the block ▶ is «Empezar» again", !column.context.switching)
    try check("A block ended before its hour gives its pending tasks back to the bandeja at once",
        column.rows[call] != nil && !column.context.planned.contains(call))
    let ideas = fixture.taskID("t5")
    column.rows[ideas]!.start()
    try check("With no session ▶ opens composition from now with the task checked",
        organizer.composing?.starts == true && organizer.composing?.tasks == [ideas])
    organizer.commitComposing()
    try check("Confirming ▶ starts a session for the task",
        fixture.runtime.sessions.snapshot().active?.objective == "Ideas para el blog" && organizer.activeTask == ideas)
    try check("Row start fixture stays hidden", !fixture.window.window.isVisible)
}
