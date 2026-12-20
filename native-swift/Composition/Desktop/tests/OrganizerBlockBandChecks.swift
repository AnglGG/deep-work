import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import ActivityDomain
import MotionSystem
@testable import PlannerUI
@testable import AppShell

/// A block with tasks, end to end on the real organizer screen (Día, 1440×900, light and dark): an own block, tasks
/// dropped into it through the grid's drop, a task typed inside it (never a Google event over it), started from its
/// compact control with the first task active, a switch and an iPhone distraction inside one task's band, and a
/// short block hovered and moved by its control. Each step leaves a frame of the storyboard. Fixture clock: Saturday.
@MainActor func organizerBlockBandChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for dark in [false, true] { try storyboard(root, dark: dark, check) }
}

@MainActor private func storyboard(_ root: URL, dark: Bool, _ check: (String, Bool) throws -> Void) throws {
    let name = dark ? "dark" : "light"
    let fixture = try OrganizerFixture(root.appendingPathComponent(name), usage: [])
    let instagram = UsageInterval(device: .iphone, bundleID: "com.burbn.instagram", appName: "Instagram", start: fixture.at(15, 40), end: fixture.at(15, 52))
    // The phone reports Instagram once it has happened.
    let clock = fixture.clock
    fixture.organizer.services.iPhoneUsage = { _ in .success(clock.now >= instagram.end.timeIntervalSince1970 * 1000 ? [instagram] : []) }
    try check("\(name) storyboard: the organizer starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!, grid = planner.grid
    func setClock(_ hour: Int, _ minute: Int = 0) { fixture.clock.now = fixture.at(hour, minute).timeIntervalSince1970 * 1000 }
    func readUsage() { var read = false; Task { await organizer.readUsage(); read = true }; spin { read } }
    shell.chooseAppearance(dark ? .dark : .light)
    organizer.mode = .day
    var frames: [URL] = []
    /// `render` false keeps the screen as the gesture left it (a render or navigation mid-drag would reset it).
    func frame(_ label: String, render: Bool = true) throws {
        if render {
            organizer.screen.drawsWindowButtons = true
            shell.navigate(.calendar)
            shell.view.frame.size = NSSize(width: 1440, height: 900)
            shell.view.layoutSubtreeIfNeeded()
            organizer.render()
            planner.scroll(toHour: 13.5)
        }
        let url = root.appendingPathComponent("\(name)-\(frames.count + 1)-\(label).png")
        try snapshot(shell.view, url); frames.append(url)
    }
    func item(_ id: String) -> PlannerItem? { planner.state.items.first { $0.id == id } }
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("block-band-\(name)-\(ProcessInfo.processInfo.processIdentifier)"))
    func drop(_ task: String, on id: String) -> Bool {
        pasteboard.clearContents(); pasteboard.writeObjects([PlannerPasteboard.item(taskID: task)])
        let box = grid.itemViews[id]!.frame
        return grid.acceptDrop(pasteboard, at: NSPoint(x: box.midX, y: box.midY))
    }

    // 1. An empty day with one own block, 15:00–17:00.
    setClock(14, 30)
    // 15:00–18:00: room for the first task's estimate + 25 % (2 h 30) and part of the second (diseño B gives each
    // dropped task its proposal capped at what the block has left, without asking).
    organizer.createBlock(title: "Bloque de foco", start: fixture.at(15), end: fixture.at(18), taskID: nil)
    guard let block = fixture.service.events.first(where: { $0.title == "Bloque de foco" })?.eventID else { try check("\(name): the block is created", false); return }
    try frame("bloque-vacio")
    try check("\(name): a block without tasks stays clean (no bands)", item(block)?.parts.isEmpty == true && grid.itemViews[block]?.bandLayout == nil)
    // The «Bloque creado… Deshacer» toast is an elevated surface, never text over the legend: its ground differs from
    // the panel's, with an edge and a shadow, in both themes.
    let toast = shell.view.toast
    toast.updateLayer()
    let appearance = shell.view.effectiveAppearance
    let panel = MotionSystem.Theme.cgColor(MotionSystem.Theme.surface, for: appearance)
    let ground = toast.layer?.backgroundColor ?? panel
    try check("\(name): the undo toast is shown with its notice (\(shell.view.notice.stringValue))",
        !toast.isHidden && shell.view.notice.stringValue.hasPrefix("Bloque creado"))
    let toPanel = contrastRatio(ground, panel), toAside = contrastRatio(ground, MotionSystem.Theme.cgColor(MotionSystem.Theme.aside, for: appearance))
    try check("\(name): the toast ground differs from the panel and the legend (\(String(format: "%.2f / %.2f", toPanel, toAside)))",
        toPanel >= 1.2 && toAside >= 1.15)
    try check("\(name): the toast has an edge and a shadow (border \(toast.layer?.borderWidth ?? 0), shadow \(toast.layer?.shadowOpacity ?? 0) · \(toast.layer?.shadowColor?.alpha ?? 0))",
        (toast.layer?.borderWidth ?? 0) >= 1 && (toast.layer?.shadowOpacity ?? 0) > 0 && (toast.layer?.shadowColor?.alpha ?? 0) > 0.1)
    // P7: the legend is hidden by default (Visualización › Mostrar leyenda); shown, the toast floats above its strip.
    func legendInShell() -> NSRect? { planner.legendFrame.map { shell.view.convert($0, from: planner) } }
    try check("\(name): the legend is hidden by default (diseño B)", legendInShell() == nil && !planner.showsLegend)
    organizer.setLegend(true); shell.view.layoutSubtreeIfNeeded(); organizer.screen.layoutSubtreeIfNeeded(); shell.view.layoutSubtreeIfNeeded()
    try check("\(name): shown on demand, the toast floats above the legend strip, clear of its text (toast \(toast.frame), legend \(legendInShell().map { "\($0)" } ?? "none"))",
        legendInShell().map { !toast.frame.intersects($0) } == true)
    organizer.setLegend(false)

    // 2–3. Tasks dragged from the column onto the block, through the grid's drop.
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3")
    let dropped = drop(practice, on: block)
    try frame("primera-tarea")
    try check("\(name): a task dropped on the block joins it as its first checklist row (no fake minutes)", dropped && organizer.state.blockTasks[block] == [BlockTask(taskID: practice)]
        && item(block)?.parts.map(\.title) == ["Práctica 4 de Redes"] && grid.itemViews[block]?.bandLayout?.bands.bands.count == 1)
    // A task typed inside the block (double click on it) is created and joins the block; no Google event is added.
    let events = fixture.service.events.count, box = grid.itemViews[block]!.frame
    let inside = NSPoint(x: box.midX, y: grid.geometry.y(fixture.at(16, 20), day: 0))
    grid.mouseDown(with: event(.leftMouseDown, grid, inside)); grid.mouseUp(with: event(.leftMouseUp, grid, inside))
    grid.mouseDown(with: event(.leftMouseDown, grid, inside, clicks: 2)); grid.mouseUp(with: event(.leftMouseUp, grid, inside, clicks: 2))
    try check("\(name): a double click inside the block drafts a task in it", grid.draftBlock == block && grid.draft?.start == fixture.at(16, 15))
    grid.draftTitle = "Repasar apuntes"; grid.commitDraft(more: false)
    let added = spin { organizer.state.blockTasks[block]?.count == 2 }
    try check("\(name): ↵ creates the task and adds it to the block with no fake minutes, without a Google event over it",
        added && organizer.state.blockTasks[block]?.last?.minutes == 0 && organizer.tasks.items.contains { $0.title == "Repasar apuntes" }
        && fixture.service.events.count == events)
    shell.undoNotice()
    try check("\(name): one «Deshacer» takes the task out of the block (and back from its origin)",
        organizer.state.blockTasks[block]?.count == 1 && spin { !organizer.tasks.items.contains { $0.title == "Repasar apuntes" } })

    _ = drop(call, on: block)
    try frame("segunda-tarea")
    try check("\(name): the second task is a second row, in order, with zero fake planned minutes",
        item(block)?.parts.map(\.id) == [practice, call] && item(block)?.parts.map(\.minutes) == [0, 0]
        && item(block)?.subtitle == "Práctica 4 de Redes · Llamar al gestor")

    // 4. Started from its control at 15:05: one control, and the first task active.
    setClock(15, 5)
    organizer.render()
    planner.showHover(block)
    let view = grid.itemViews[block]!, play = view.play!
    try check("\(name): one start control for a block with tasks, pinned to its top-right padding, «Empezar bloque»", view.subviews.filter { $0 is PlannerStartButton }.count == 1
        && !play.isHidden && abs(play.frame.maxX - (view.bounds.width - view.border - 4)) < 0.01 && play.frame.minY < 8
        && play.toolTip == "Empezar bloque" && !play.running)
    play.mouseDown(with: event(.leftMouseDown, play, NSPoint(x: 12, y: 12))); play.mouseUp(with: event(.leftMouseUp, play, NSPoint(x: 12, y: 12)))
    try check("\(name): a click on the control starts the block with its first task active", spin { organizer.openSession != nil }
        && organizer.openSession.map { organizer.sessionBlock($0) == block } == true && organizer.activeTask == practice)
    try frame("empezado")
    try check("\(name): the active task's band is highlighted", item(block)?.active == true && item(block)?.parts.map(\.active) == [true, false])
    let running = grid.itemViews[block]!.play!
    try check("\(name): while it runs the same spot shows ■ «Terminar bloque»", running.running && !running.isHidden && running.toolTip == "Terminar bloque"
        && abs(running.frame.maxX - (grid.itemViews[block]!.bounds.width - grid.itemViews[block]!.border - 4)) < 0.01)

    // 5. A switch at 15:30 (dropping on the running block, no question), before and after, and Instagram 15:40–15:52 inside it.
    setClock(15, 30)
    try frame("cambio-antes")
    try check("\(name): before the switch the first task is the active row", item(block)?.parts.map(\.active) == [true, false])
    _ = drop(call, on: block)
    try check("\(name): dropping a task on the running block switches focus without asking", planner.durationPrompt == nil && organizer.activeTask == call)
    try frame("cambio-despues")
    try check("\(name): after the switch the second row is the active one, the first keeps its time",
        item(block)?.parts.map(\.active) == [false, true] && (item(block)?.parts.first?.realMinutes ?? 0) == 25)
    setClock(15, 55)
    // P1: the activity data arriving moves nothing on the grid.
    organizer.render()
    let framesBefore = grid.itemViews.mapValues(\.frame)
    readUsage()
    organizer.render()
    try check("\(name): every event keeps its frame when the activity strip fills (\(framesBefore.count) boxes)",
        !framesBefore.isEmpty && grid.itemViews.mapValues(\.frame) == framesBefore)
    try frame("distraccion")
    let parts = item(block)?.parts ?? []
    try check("\(name): real time per band, the distraction in the band of the task it fell in",
        parts.count == 2 && parts[0].realMinutes == 25 && parts[1].realMinutes == 25 && parts[0].distractionMinutes == 0
        && parts[1].distractionMinutes == 12 && parts[1].active)
    // The block's summary is the sum of its rows: 25 + 25 min, of which 12 distracted.
    let summary = item(block).flatMap { PlannerText.rowsSummary($0) }
    try check("\(name): the block's summary sums its rows («En curso · 50 min de 3 h · 12 min distraído»)",
        summary?.time == PlannerText.duration(parts.reduce(0) { $0 + $1.realMinutes }) + " de 3 h"
        && summary?.distracted == PlannerText.duration(parts.reduce(0) { $0 + $1.distractionMinutes }) + " distraído"
        && grid.itemViews[block]?.bandLayout?.subTop != nil)
    let rows = grid.itemViews[block]!.bandLayout!.bands.bands.map(\.rect), inner = grid.itemViews[block]!.bounds
    try check("\(name): the rows sit inside the running block, one height, no overlap",
        rows.count == 2 && rows.allSatisfy { inner.contains($0) && $0.height == PlannerBands.row } && rows[0].maxY < rows[1].minY)
    // P2: the distracted row names its app; there is no apps line under the rows.
    let distracted = parts.count == 2 ? PlannerItemView.rowTail(parts[1], more: 0, room: rows[1].width - 12, title: parts[1].title) : []
    try check("\(name): the distracted row says «12 min Instagram» (\(distracted.map(\.text).joined()))",
        parts.count == 2 && parts[1].distractionApp == "Instagram" && distracted.first.map { $0.red && $0.text == "12 min Instagram" } == true)
    try check("\(name): the now line stops at the running block", grid.nowLine.map { $0.segments.allSatisfy { !$0.intersects(grid.itemViews[block]!.frame.insetBy(dx: PlannerGrid.nowInset, dy: 0)) } } == true)

    // P5 / round 4: ■ finishes the block's one session. The block keeps a quiet ✓ (never ▶) and «Terminado · …»;
    // «Deshacer» and ↻ «Reanudar bloque» reopen that same session (same id, nothing duplicated, the gap a pause).
    let recordID = organizer.openSession?.id ?? ""
    func clickControl() { let p = grid.itemViews[block]!.play!; p.mouseDown(with: event(.leftMouseDown, p, NSPoint(x: 12, y: 12))); p.mouseUp(with: event(.leftMouseUp, p, NSPoint(x: 12, y: 12))) }
    /// The block's saved sessions (`records()` lists finished ones; the open session is not among them).
    func blockRecords() -> [SessionRecord] {
        organizer.runtime.sessions.records().filter { record in PlannedEvents.event(record).map { $0.eventID == block } == true || record.id == recordID }
    }
    func saved() -> SessionRecord? { organizer.runtime.sessions.records().first { $0.id == recordID && $0.phase == "finished" } }
    clickControl()
    let finished = spin { organizer.openSession == nil }
    grid.hover(id: nil)
    try frame("terminado")
    try check("\(name): ■ finishes the block and offers «Deshacer» (\(shell.view.notice.stringValue))",
        finished && !shell.view.toast.isHidden && shell.view.notice.stringValue.hasPrefix("Bloque terminado") && item(block)?.active != true)
    let done = grid.itemViews[block]!
    try check("\(name): after finishing, the block keeps a quiet ✓ where ■ was, never ▶, and says «Terminado · 50 min de 3 h · 12 min distraído» (finished \(item(block)?.finished == true), mode \(String(describing: done.play?.mode)), hidden \(done.play?.isHidden == true), sub \(done.bandLayout?.subTop != nil), \(item(block).flatMap { PlannerText.rowsSummary($0) }.map { $0.time + " " + ($0.distracted ?? "-") } ?? "nil"), records \(organizer.runtime.sessions.records().map { "\($0.id == recordID) \($0.phase) \($0.source ?? "-") \(PlannedEvents.event($0)?.eventID == block)" }))",
        item(block)?.finished == true && done.play?.mode == .finished && done.play?.isHidden == false && !done.startable && done.finishedBlock
        && done.bandLayout?.subTop != nil && item(block).flatMap { PlannerText.rowsSummary($0) }.map { $0.time == "50 min de 3 h" && $0.distracted == "12 min distraído" } == true)
    let firstElapsed = saved()?.elapsedMs ?? 0, count = blockRecords().count
    try check("\(name): the finished session is one record, the block's (\(Int(firstElapsed / 60000)) min)", count == 1 && saved() != nil && abs(firstElapsed - 50 * 60000) < 60000)
    shell.undoNotice()
    let reopened = spin { organizer.openSession.map { organizer.sessionBlock($0) == block && $0.phase == "running" } == true }
    organizer.render()
    try frame("deshacer-reabre")
    try check("\(name): «Deshacer» reopens the same session (same id), running, with ■ back; no saved copy is left behind", reopened && item(block)?.active == true
        && organizer.openSession?.id == recordID && grid.itemViews[block]?.play?.running == true && item(block)?.finished == false
        && blockRecords().isEmpty && abs((organizer.openSession?.elapsedMs ?? 0) - firstElapsed) < 1000)

    // Finished again at 16:00: 55 min, not 50 + 55. A second start is refused by the organizer and by the calendar.
    setClock(16, 0); organizer.render(); clickControl()
    let again = spin { organizer.openSession == nil }
    let secondElapsed = saved()?.elapsedMs ?? 0
    try check("\(name): finished again, its time continues (\(Int(secondElapsed / 60000)) min) in the same record", again && abs(secondElapsed - 55 * 60000) < 60000 && blockRecords().count == 1)
    organizer.startBlock(block)
    try check("\(name): starting a finished block opens no new session (\(shell.view.notice.stringValue))",
        organizer.openSession == nil && blockRecords().count == 1 && shell.view.notice.stringValue.contains("ya está terminado"))
    let calendarRefuses: Bool = {
        guard let event = organizer.reading.events.first(where: { $0.eventID == block }) else { return false }
        do { _ = try organizer.runtime.calendar.preparedSession(event, fromSchedule: true, minutes: nil, objective: "Bloque de foco"); return false } catch { return true }
    }()
    try check("\(name): the calendar itself refuses a second session for the finished block", calendarRefuses && organizer.openSession == nil)

    // ↻ on hover while its hours last: at 16:10 the same session goes on; the 10 minutes between are a pause.
    setClock(16, 10); organizer.render()
    planner.showHover(block)
    let resumeView = grid.itemViews[block]!
    try frame("reanudar-hover", render: false)
    try check("\(name): hovering the finished block offers ↻ «Reanudar bloque»", resumeView.play?.mode == .resume && resumeView.play?.toolTip == "Reanudar bloque" && item(block)?.resumable == true)
    clickControl()
    let resumed = spin { organizer.openSession.map { $0.id == recordID && $0.phase == "running" } == true }
    organizer.render()
    try frame("reanudado")
    try check("\(name): resuming replaces the stale «ya está terminado» with «Bloque reanudado» and its Deshacer (\(shell.view.notice.stringValue))",
        !shell.view.toast.isHidden && shell.view.notice.stringValue.hasPrefix("Bloque reanudado") && !shell.view.notice.stringValue.contains("ya está terminado"))
    try check("\(name): ↻ reopens the same session (same id), running, nothing duplicated", resumed && blockRecords().isEmpty && item(block)?.active == true
        && abs((organizer.openSession?.elapsedMs ?? 0) - secondElapsed) < 1000)
    setClock(16, 15); organizer.render(); clickControl()
    let third = spin { organizer.openSession == nil }, thirdElapsed = saved()?.elapsedMs ?? 0
    try check("\(name): the pause before resuming is not counted (\(Int(thirdElapsed / 60000)) min = 55 + 5)", third && abs(thirdElapsed - 60 * 60000) < 60000)
    shell.undoNotice()
    try check("\(name): «Deshacer» once more leaves the block running", spin { organizer.openSession?.id == recordID && organizer.openSession?.phase == "running" })

    // 6. A short 30-min block, hovered: the compact control.
    organizer.createBlock(title: "Llamada", start: fixture.at(18), end: fixture.at(18, 30), taskID: nil)
    guard let short = fixture.service.events.first(where: { $0.title == "Llamada" })?.eventID else { try check("\(name): the short block is created", false); return }
    organizer.render()
    planner.showHover(short)
    let shortView = grid.itemViews[short]!, shortPlay = shortView.play!
    try frame("bloque-corto-hover", render: false)
    try check("\(name): the short block shows the control inside its box, clear of its title",
        !shortPlay.isHidden && shortView.bounds.contains(shortPlay.frame) && shortPlay.frame.minX >= shortView.border + 11 + shortView.textWidth - shortView.controlReserve)

    // 7. Dragged by its control: mid-move and after (Google moves it; «Deshacer» stays offered).
    let path = [NSPoint(x: 12, y: 12), NSPoint(x: 12, y: 42), NSPoint(x: 12, y: 72)]
    let down = event(.leftMouseDown, shortPlay, path[0]), middle = event(.leftMouseDragged, shortPlay, path[1])
    let last = event(.leftMouseDragged, shortPlay, path[2]), up = event(.leftMouseUp, shortPlay, path[2])
    try check("\(name): before the drag the last change's toast is up (\(shell.view.notice.stringValue))", !shell.view.toast.isHidden && shell.undoAction != nil)
    shortPlay.mouseDown(with: down); shortPlay.mouseDragged(with: middle)
    shell.view.layoutSubtreeIfNeeded()   // the shell lays its notice out on the next pass, as the window would
    try check("\(name): a new drag folds the previous toast (⌘Z still undoes it) and the moving block shows its grip",
        shell.view.toast.isHidden && shell.undoAction != nil && grid.itemViews[short]?.grip == true)
    try frame("arrastrando-por-el-control", render: false)
    shortPlay.mouseDragged(with: last); shortPlay.mouseUp(with: up)
    try check("\(name): on mouse up the grip goes", grid.itemViews.values.allSatisfy { !$0.grip })
    let moved = spin { fixture.service.events.first { $0.eventID == short }.flatMap { CalendarDates.parse($0.start) } == fixture.at(19) }
    try frame("movido")
    try check("\(name): a drag that begins on the control moves the block (one hour later) and does not start it",
        moved && organizer.openSession.map { organizer.sessionBlock($0) == block } == true)
    try check("\(name): the storyboard frames exist", frames.count == 14 && frames.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
}

private func contrastRatio(_ a: CGColor, _ b: CGColor) -> Double {
    func luminance(_ color: CGColor) -> Double {
        let c = NSColor(cgColor: color)!.usingColorSpace(.sRGB)!
        func channel(_ v: CGFloat) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
    }
    let x = luminance(a), y = luminance(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

@MainActor private func event(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
        context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
}
