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
    setClock(fixture.at(14)); planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing()
    setClock(fixture.at(14, 20)); organizer.render(); shell.refresh()
    guard let running = fixture.runtime.sessions.snapshot().active else { try check("A task block session runs", false); return }
    try check("While it runs the task's time and the focus count it",
        (organizer.taskTimes(in: today).tasks[practice]?.seconds ?? 0) >= 1200 && organizer.taskTimes(in: today).focus > focusBefore)
    fixture.runtime.settleNow() // its start is in the calendar before the discard, as it is a frame after the drop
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
    try check("…the notch says «Bloque descartado» with «Deshacer»", shell.notchNotice?.text == DesktopOrganizer.discardNotice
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
    // Something changed elsewhere, and another session under way: it can still come back afterwards.
    let file = organizer.services.directory.appendingPathComponent("descartada.json")
    organizer.discardSession(); shell.forgetUndo(); let onDisk = FileManager.default.fileExists(atPath: file.path)
    try fixture.runtime.commands.start(objective: "Otra"); shell.undoLast()
    let busy = fixture.runtime.sessions.snapshot().active?.objective == "Otra" && shell.notice.contains("Termínala")
    setClock(fixture.at(14, 40)); try fixture.runtime.commands.finish(); shell.undoLast()
    try check("Discarded, with a change from elsewhere and another session in between, it still comes back whole",
        onDisk && busy && fixture.runtime.sessions.snapshot().active?.id == paused.active?.id && fixture.runtime.sessions.snapshot().elapsedMs == paused.elapsedMs && !FileManager.default.fileExists(atPath: file.path))
    // The app closed right after: it is offered once he is back, for an hour.
    func reopened(after minutes: Int) { setClock(Date(timeIntervalSince1970: fixture.clock.now / 1000).addingTimeInterval(Double(minutes) * 60)); shell.undoSteps = []; shell.notify(""); organizer.discardLooked = false; shell.windowVisible = true; shell.applicationActive = true; organizer.render() }
    organizer.discardSession(); reopened(after: 5); let told = shell.notice
    shell.undoNotice()
    try check("Closed after discarding, it is offered when he is back and brings it whole (\(told))", told.hasPrefix("Descartaste «") && fixture.runtime.sessions.snapshot().active?.id == paused.active?.id
        && fixture.runtime.sessions.snapshot().elapsedMs == paused.elapsedMs)
    // Discarded from the notch before the window is opened: it is offered once, and ⌘Z does not get stuck in it.
    shell.windowVisible = false; organizer.discardLooked = false; shell.undoSteps = []; organizer.discardSession(); shell.notify(""); shell.windowVisible = true; organizer.render()
    let steps = shell.undoSteps.count; shell.undoLast(); let again = fixture.runtime.sessions.snapshot().active?.id == paused.active?.id; shell.undoLast()
    try check("Discarded with the window closed, it comes back once and ⌘Z goes on (\(steps), \(shell.notice))", steps == 1 && again && shell.undoSteps.isEmpty && !shell.notice.contains("Termínala"))
    organizer.discardSession(); shell.offerUndo("Otra cosa") {}; shell.forgetUndo()
    try check("…and with something else forgotten after it, ⌘Z does not jump to it", shell.undoSteps.isEmpty)
    try fixture.runtime.commands.restore(try JSONDecoder().decode(SessionDiscardReceipt.self, from: Data(contentsOf: file)))
    organizer.discardSession(); let whole = try Data(contentsOf: file); reopened(after: 61)
    try check("…but not hours later", !shell.notice.hasPrefix("Descartaste") && !FileManager.default.fileExists(atPath: file.path))
    try fixture.runtime.commands.restore(try JSONDecoder().decode(SessionDiscardReceipt.self, from: whole))
    try whole.write(to: file); reopened(after: 0)
    try check("…nor if it never went", !shell.notice.hasPrefix("Descartaste"))
    shell.windowVisible = false; shell.applicationActive = false
    try fixture.runtime.commands.finish()

    // Tareas' bin: the day review's delete, with its undo.
    let gone = fixture.taskID("t2")
    var outcome: String?? = .none
    organizer.deleteFromNotch(gone) { refusal, _ in outcome = .some(refusal) }
    spin { outcome != nil }
    try check("The bin deletes the task in its origin", outcome == .some(nil) && organizer.tasks.item(id: gone) == nil
        && fixture.source.writes.contains { $0.change == .delete && $0.originID == "t2" })
    shell.undoNotice()
    spin { organizer.tasks.item(id: gone) != nil }
    try check("«Deshacer» brings it back", organizer.tasks.item(id: gone) != nil)

    // The same bin through the notch as production wires it (OrganizerNotch over a hidden SystemNotchSurface): the
    // notch itself offers «title · borrada · Deshacer» right after the delete, and «Deshacer» puts the row back.
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in },
                                     watchesScreenCapture: false) { _ in }
    let notchTabs = OrganizerNotch(notch: surface, organizer: organizer, now: { Date(timeIntervalSince1970: fixture.clock.now / 1000) })
    let view = surface.view
    view.state.notchWidth = 185; view.state.notchHeight = 32; view.state.tab = .tasks; view.state.hover(true)
    func fit() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    // A hidden window carries the synthetic pointer events, as the notch's panel does on screen.
    let notchWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
    notchWindow.isReleasedWhenClosed = false; notchWindow.contentView = view
    organizer.render(); fit()
    guard let list = view.tasksView else { try check("The notch opens on Tareas", false); return }
    let listed = list.tasks.map(\.id)
    /// The notch is always black: each state is rendered dark and, with the system in light, again as «-light»; the
    /// two must be the same pixels (nothing in the notch follows the system's appearance).
    var differing: [String] = []
    func shoot(_ name: String) throws {
        var pixels: [Data] = []
        for (look, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            notchWindow.appearance = NSAppearance(named: appearance); view.needsDisplay = true; list.needsDisplay = true
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!; view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("notch-tasks-\(name)-\(look).png"))
            pixels.append(Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh))
        }
        notchWindow.appearance = NSAppearance(named: .darkAqua)
        if pixels[0] != pixels[1] { differing.append(name) }
    }
    /// A synthetic pointer event at `point` (in the list), sent to the list as AppKit's tracking area would.
    func move(to point: NSPoint) {
        let event = NSEvent.mouseEvent(with: .mouseMoved, location: list.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: notchWindow.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        list.mouseMoved(with: event); list.layoutSubtreeIfNeeded()
    }
    /// What a click at the middle of `button` would hit in the window.
    func hits(_ button: NSView) -> Bool {
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        return view.hitTest(view.superview?.convert(point, from: nil) ?? point) === button
    }
    try shoot("before-delete")
    func row(_ id: String) -> CGFloat? { list.rows.first { if case .task(let task) = $0.row { task.id == id } else { false } }?.y }
    guard let y = row(gone) else { try check("The task is listed in the notch", false); return }
    move(to: NSPoint(x: 120, y: y + 12))
    try check("A synthetic pointer move over «Revisar presupuesto» shows its bin there, and a click at the bin hits it",
        list.hoveredID == gone && !list.trash.isHidden && list.trash.taskID == gone && hits(list.trash))
    try shoot("hover-delete")
    let tall = view.state.height
    // The click itself goes through the button's own action path (a synthetic down/up pair no longer runs NSButton's
    // tracking loop since the macOS 27 SDK).
    list.trash.performClick(nil)
    spin { view.feed.undo != nil }
    fit()
    try shoot("deleted-undo")
    try check("Right after the bin the notch says «Revisar presupuesto · borrada» with «Deshacer», the row gone",
        view.feed.undo == ShellNotchUndoNotice(text: "borrada", detail: "Revisar presupuesto") && !list.undoButton.isHidden
            && list.undoButton.frame.minY >= list.bounds.height - NotchTasksView.fieldHeight && row(gone) == nil && organizer.tasks.item(id: gone) == nil
            && abs(view.state.height - tall - Double((view.feed.canCreate ? 0 : NotchTasksView.footerHeight) - NotchTasksView.rowHeight)) < 0.5)
    try check("…and the panel stays open on Tareas while it does", view.state.isOpen && view.state.shownTab == .tasks && !view.state.nudging)
    try check("…its «Deshacer» is the notch's undo pill and a click at it hits it",
        list.undoButton.pill && list.undoButton.prominent && list.undoButton.caption == "Deshacer" && hits(list.undoButton))
    list.undoButton.performClick(nil)
    try check("«Deshacer» in the notch hides the notice at once", view.feed.undo == nil && list.undoButton.isHidden)
    spin { organizer.tasks.item(id: gone) != nil && view.feed.tasks.contains { $0.id == gone } }
    fit()
    move(to: NSPoint(x: 120, y: -40))
    try shoot("restored")
    try check("The notch renders the same in dark and light (always black; \(differing) differ)", differing.isEmpty)
    try check("…and the task is back in the notch's list, in its place", row(gone) != nil && list.tasks.map(\.id) == listed
        && view.state.height == tall)
    shell.undoNotice()
    spin(timeout: 0.3) { false }
    // The restore may come back under a new origin id, so the copy is counted by its title.
    let copies = organizer.tasks.items.filter { $0.title == "Revisar presupuesto" }.count
    try check("The window's «Deshacer» after the notch's does nothing more (one task, listed once; copies \(copies))",
        copies == 1 && organizer.tasks.item(id: gone) != nil && view.feed.tasks.filter { $0.id == gone }.count == 1)

    let kept = fixture.taskID("t3")
    fixture.source.rejected.insert("t3")
    surface.events.delete?(kept)
    spin { view.feed.tasks.contains { $0.id == kept && $0.error != nil } }
    fit()
    try check("A refusal keeps the task and says why, without a modal or an undo notice",
        organizer.tasks.item(id: kept) != nil && view.feed.undo == nil && fixture.window.window.attachedSheet == nil && NSApp.modalWindow == nil)
    notchTabs.undoVisible = 0.2
    let last = fixture.taskID("t1")
    surface.events.delete?(last)
    spin { view.feed.undo != nil }
    let offered = view.feed.undo != nil
    spin(timeout: 1) { view.feed.undo == nil }
    try check("The notice leaves on its own after its time", offered && view.feed.undo == nil)
    notchTabs.stop()
    try check("Discard fixture stays hidden", !fixture.window.window.isVisible && !notchWindow.isVisible)
}

final class NotchPreferencesStub: ShellNotchPreferences { var notchEnabled = true }
