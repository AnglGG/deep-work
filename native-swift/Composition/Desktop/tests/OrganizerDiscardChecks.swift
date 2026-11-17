import AppKit
@testable import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// The notch's destructive answers through the real organizer: «Eliminar» drops a block's running session with no
/// time anywhere (records, focus, day log, calendar) and «Deshacer» brings it back exactly; the Tareas bin deletes
/// in the origin with its undo, and a refusal keeps the task with a visible reason.
@MainActor func organizerDiscardChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Discard fixture starts", try fixture.start())
    let organizer = fixture.organizer, shell = fixture.app.shell!, planner = organizer.screen.planner
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    let today = DateInterval(start: fixture.today, duration: 86_400)

    // An earlier session of the day, finished: it must not flash as «terminada» when the next one is discarded.
    let earlier = fixture.event("Mañana", fixture.at(9), fixture.at(10))
    fixture.service.events.append(earlier)
    try fixture.finishedSession(from: earlier, fixture.at(9), fixture.at(9, 40))
    let before = fixture.runtime.sessions.records()
    let focusBefore = organizer.taskTimes(in: today).focus

    // A block of a task started by dropping it on the hour (the session runs with the task active), worked 20 min.
    let practice = fixture.taskID("t1")
    setClock(fixture.at(14)); planner.onDropTask(practice, fixture.at(14, 15))
    setClock(fixture.at(14, 20)); organizer.render(); shell.refresh()
    guard let running = fixture.runtime.sessions.snapshot().active else { try check("A task block session runs", false); return }
    try check("While it runs the task's time and the focus count it",
        (organizer.taskTimes(in: today).tasks[practice]?.seconds ?? 0) >= 1200 && organizer.taskTimes(in: today).focus > focusBefore)
    let events = fixture.service.events.map { "\($0.eventID)|\($0.title)|\($0.start)|\($0.end)|\($0.notes)" }
    let elapsed = fixture.runtime.sessions.snapshot().elapsedMs

    organizer.discardSession()
    shell.refresh()
    try check("«Eliminar»: no active session and no new record (nothing for history)",
        fixture.runtime.sessions.snapshot().active == nil && fixture.runtime.sessions.records().map(\.id) == before.map(\.id))
    try check("…no time for the task, nor focus, nor the day log",
        organizer.taskTimes(in: today).tasks[practice] == nil && organizer.taskTimes(in: today).focus == focusBefore
            && ((organizer.dayLog(fixture.today, list: nil)?["tasks"] as? [[String: Any]]) ?? []).allSatisfy {
                (($0["task"] as? [String: Any])?["originID"] as? String) != "t1" || (($0["realMinutes"] as? Int) ?? 0) == 0 && (($0["sessions"] as? Int) ?? 0) == 0 })
    try check("…the shell does not show the earlier session as just finished", shell.presentation.phase == "ready")
    try check("…the notch says «Sesión eliminada» with «Deshacer»", shell.notchNotice?.text == DesktopOrganizer.discardNotice
        && shell.notchNotice?.fold == "Deshacer")
    organizer.render()
    spin(timeout: 1) { false }
    try check("…and the calendar is left as it was (no write, the block's event untouched)",
        fixture.service.events.map { "\($0.eventID)|\($0.title)|\($0.start)|\($0.end)|\($0.notes)" } == events)

    setClock(fixture.at(14, 20).addingTimeInterval(5))
    shell.notchNotice?.onFold()
    let back = fixture.runtime.sessions.snapshot()
    try check("«Deshacer» brings back the same session, running, with its time and its task",
        back.active?.id == running.id && back.active?.phase == "running" && back.active?.startedAt == running.startedAt
            && back.elapsedMs >= elapsed && organizer.activeTask == practice && shell.notchNotice == nil)
    shell.notchNotice?.onFold()
    try check("A second «Deshacer» does nothing", fixture.runtime.sessions.snapshot().active?.id == running.id)

    // Paused: the toast's undo (⌘Z) restores the exact time.
    try fixture.runtime.commands.pause()
    let paused = fixture.runtime.sessions.snapshot()
    organizer.discardSession()
    setClock(fixture.at(14, 30))
    shell.undoNotice()
    let restored = fixture.runtime.sessions.snapshot()
    try check("Undo from the toast restores a paused session with its exact elapsed time",
        restored.active?.id == paused.active?.id && restored.active?.phase == "paused" && restored.elapsedMs == paused.elapsedMs)
    try fixture.runtime.commands.finish()

    // Tareas' bin: the day review's delete, with its undo.
    let gone = fixture.taskID("t2")
    var outcome: String?? = .none
    organizer.deleteFromNotch(gone) { outcome = .some($0) }
    spin { outcome != nil }
    try check("The bin deletes the task in its origin", outcome == .some(nil) && organizer.tasks.item(id: gone) == nil
        && fixture.source.writes.contains { $0.change == .delete && $0.originID == "t2" })
    shell.undoNotice()
    spin { organizer.tasks.item(id: gone) != nil }
    try check("«Deshacer» brings it back", organizer.tasks.item(id: gone) != nil)

    let kept = fixture.taskID("t3")
    fixture.source.rejected.insert("t3")
    outcome = .none
    organizer.deleteFromNotch(kept) { outcome = .some($0) }
    spin { outcome != nil }
    try check("A refusal keeps the task and says why, without a modal", (outcome ?? nil) != nil && organizer.tasks.item(id: kept) != nil
        && fixture.window.window.attachedSheet == nil && NSApp.modalWindow == nil)
    try check("Discard fixture stays hidden", !fixture.window.window.isVisible)
}
