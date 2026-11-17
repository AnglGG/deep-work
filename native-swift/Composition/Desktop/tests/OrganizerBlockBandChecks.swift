import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import ActivityDomain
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
    organizer.createBlock(title: "Bloque de foco", start: fixture.at(15), end: fixture.at(17), taskID: nil)
    guard let block = fixture.service.events.first(where: { $0.title == "Bloque de foco" })?.eventID else { try check("\(name): the block is created", false); return }
    try frame("bloque-vacio")
    try check("\(name): a block without tasks stays clean (no bands)", item(block)?.parts.isEmpty == true && grid.itemViews[block]?.bandLayout == nil)

    // 2–3. Tasks dragged from the column onto the block, through the grid's drop.
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3")
    let dropped = drop(practice, on: block)
    planner.confirmDuration(60)
    try frame("primera-tarea")
    try check("\(name): a task dropped on the block joins it as its first band", dropped && organizer.state.blockTasks[block] == [BlockTask(taskID: practice, minutes: 60)]
        && item(block)?.parts.map(\.title) == ["Práctica 4 de Redes"] && grid.itemViews[block]?.bandLayout?.bands.bands.count == 1)
    _ = drop(call, on: block); planner.confirmDuration(30)
    try frame("segunda-tarea")
    try check("\(name): the second task is a second band, in order, each with its planned minutes",
        item(block)?.parts.map(\.id) == [practice, call] && item(block)?.parts.map(\.minutes) == [60, 30]
        && item(block)?.subtitle == "Práctica 4 de Redes · Llamar al gestor")

    // A task typed inside the block (double click on it) is created and joins the block; no Google event is added.
    let events = fixture.service.events.count, box = grid.itemViews[block]!.frame
    let inside = NSPoint(x: box.midX, y: grid.geometry.y(fixture.at(16, 20), day: 0))
    grid.mouseDown(with: event(.leftMouseDown, grid, inside)); grid.mouseUp(with: event(.leftMouseUp, grid, inside))
    grid.mouseDown(with: event(.leftMouseDown, grid, inside, clicks: 2)); grid.mouseUp(with: event(.leftMouseUp, grid, inside, clicks: 2))
    try check("\(name): a double click inside the block drafts a task in it", grid.draftBlock == block && grid.draft?.start == fixture.at(16, 15))
    grid.draftTitle = "Repasar apuntes"; grid.commitDraft(more: false)
    let added = spin { organizer.state.blockTasks[block]?.count == 3 }
    try check("\(name): ↵ creates the task and adds it to the block with its minutes, without a Google event over it",
        added && organizer.state.blockTasks[block]?.last?.minutes == 30 && organizer.tasks.items.contains { $0.title == "Repasar apuntes" }
        && fixture.service.events.count == events)
    shell.undoNotice()
    try check("\(name): one «Deshacer» takes the task out of the block (and back from its origin)",
        organizer.state.blockTasks[block]?.count == 2 && spin { !organizer.tasks.items.contains { $0.title == "Repasar apuntes" } })

    // 4. Started from its control at 15:05: one control, and the first task active.
    setClock(15, 5)
    organizer.render()
    planner.showHover(block)
    let view = grid.itemViews[block]!, play = view.play!
    try check("\(name): one start control for a block with tasks, at its top-right", view.subviews.filter { $0 is PlannerStartButton }.count == 1
        && !play.isHidden && play.frame.maxX > view.bounds.width - 40 && play.frame.minY < 8)
    play.mouseDown(with: event(.leftMouseDown, play, NSPoint(x: 12, y: 12))); play.mouseUp(with: event(.leftMouseUp, play, NSPoint(x: 12, y: 12)))
    try check("\(name): a click on the control starts the block with its first task active", spin { organizer.openSession != nil }
        && organizer.openSession.map { organizer.sessionBlock($0) == block } == true && organizer.activeTask == practice)
    try frame("empezado")
    try check("\(name): the active task's band is highlighted", item(block)?.active == true && item(block)?.parts.map(\.active) == [true, false])

    // 5. A switch at 15:30 (dropping on the running block, no question) and Instagram 15:40–15:52 inside it.
    setClock(15, 30)
    organizer.render()
    _ = drop(call, on: block)
    try check("\(name): dropping a task on the running block switches focus without asking", planner.durationPrompt == nil && organizer.activeTask == call)
    setClock(15, 55)
    readUsage()
    try frame("distraccion")
    let parts = item(block)?.parts ?? []
    try check("\(name): real time per band, the distraction in the band of the task it fell in",
        parts.count == 2 && parts[0].realMinutes == 25 && parts[1].realMinutes == 25 && parts[0].distractionMinutes == 0
        && parts[1].distractionMinutes == 12 && parts[1].active)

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
    shortPlay.mouseDown(with: down); shortPlay.mouseDragged(with: middle)
    try frame("arrastrando-por-el-control", render: false)
    shortPlay.mouseDragged(with: last); shortPlay.mouseUp(with: up)
    let moved = spin { fixture.service.events.first { $0.eventID == short }.flatMap { CalendarDates.parse($0.start) } == fixture.at(19) }
    try frame("movido")
    try check("\(name): a drag that begins on the control moves the block (one hour later) and does not start it",
        moved && organizer.openSession.map { organizer.sessionBlock($0) == block } == true)
    try check("\(name): the storyboard frames exist", frames.count == 8 && frames.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
}

@MainActor private func event(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
        context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
}
