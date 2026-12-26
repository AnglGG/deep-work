import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
@testable import PlannerUI
@testable import AppShell

/// Failures seen on a recording, each as it happened: a block with its session moved and
/// resized more than once against Google's versions, «Empezar» on the block already running, deleting it while it
/// runs, placing a block at the minute now, and the tasks shown inside their block.
@MainActor func organizerRecordingChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try runningBlockChecks(root.appendingPathComponent("running"), check)
    try nowDropChecks(root.appendingPathComponent("now"), check)
}

@MainActor private func runningBlockChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, service = fixture.service, shell = fixture.app.shell!, planner = organizer.screen.planner
    func set(_ hour: Int, _ minute: Int) { fixture.clock.now = fixture.at(hour, minute).timeIntervalSince1970 * 1000 }
    set(14, 20)
    organizer.createBlock(title: "Interpretaciones de salón", start: fixture.at(14, 15), end: fixture.at(14, 45), taskID: nil)
    let id = service.events.first { $0.title == "Interpretaciones de salón" }!.eventID
    organizer.render()
    organizer.startBlock(id)
    fixture.runtime.settleNow()
    let session = organizer.openSession?.id
    organizer.render()
    try check("Just started (no time of its own yet), its block is already the active one, without «Empezar»",
        planner.state.items.first { $0.id == id }?.active == true)
    set(14, 25) // five minutes in: the session has time of its own and is drawn on its block
    try check("The block's session runs", session != nil && organizer.openSession.map(organizer.sessionBlock) == id)

    // Google holds what is being worked (the block became its session's stretch): a move or resize changes the plan
    // the session keeps, so the planner draws the new hours, and never the worked hours in Google.
    service.versioned = true; service.writeDelay = 0.05
    func item() -> PlannerItem? { planner.state.items.first { $0.id == id } }
    func stored() -> CalendarEvent? { service.events.first { $0.eventID == id } }
    try check("While it runs, Google holds the block as its session's stretch", stored()?.isSegment == true && organizer.reading.worked[id] != nil)
    func change(_ start: Date, _ end: Date) -> Bool {
        shell.notify("")
        organizer.changeBlock(id, start: start, end: end)
        return spin(timeout: 3) { !shell.view.notice.stringValue.isEmpty } && shell.view.notice.stringValue == "Bloque movido."
    }
    let resized = change(fixture.at(14, 15), fixture.at(15, 15))
    try check("Resizing the running block to an hour is kept as its plan", resized && item()?.end == fixture.at(15, 15))
    let moved = change(fixture.at(14), fixture.at(15))
    try check("Moving it right after: the planner has the new hours", moved && item().map { $0.start == fixture.at(14) && $0.end == fixture.at(15) } == true)
    let shortened = change(fixture.at(14), fixture.at(14, 30))
    try check("Shortening it while its session runs is drawn", shortened && item()?.end == fixture.at(14, 30))
    _ = change(fixture.at(14), fixture.at(15))
    try check("Google keeps the worked start, not the plan's", stored()?.start == CalendarDates.text(fixture.at(14, 20)))
    service.versioned = false; service.writeDelay = 0
    // A pause is a gap in the block, named «Pausa · N min»; the block in Google ends there and the next stretch is its own.
    set(14, 30); try fixture.runtime.commands.pause(); fixture.runtime.settleNow()
    set(14, 45); try fixture.runtime.commands.resume(); fixture.runtime.settleNow()
    organizer.render()
    try check("Seguir shows the continuation before the first tick", item()?.start == fixture.at(14, 45))
    set(14, 50); organizer.render()
    let pause = DateInterval(start: fixture.at(14, 30), end: fixture.at(14, 45))
    func gaps() -> [PlannerItem] { planner.state.items.filter { $0.kind == .event && $0.pauseOwner == id } }
    try check("A long pause leaves the timer and tasks on the continuation", item()?.start == pause.end
        && gaps().first?.start == pause.start && gaps().first?.end == pause.end && item()?.active == true)
    planner.onDescribePause(id, pause.start, nil, "Recado", false)
    try check("Renaming the pause leaves the original session running", gaps().first?.title == "Recado" && organizer.openSession?.id == session)
    fixture.window.window.setContentSize(NSSize(width: 1440, height: 900))
    organizer.render(); fixture.window.window.layoutIfNeeded(); fixture.window.window.displayIfNeeded()
    try snapshot(organizer.screen.planner.grid, root.appendingPathComponent("pause-gap.png"))
    try check("Google: the block ends at the pause and the stretch after it is its own event",
              stored()?.end == CalendarDates.text(fixture.at(14, 30)) && service.events.contains { $0.url.hasPrefix("deepwork://session/") })
    let grid = planner.grid
    guard let earlier = grid.placements.first(where: { $0.item.kind == .session && $0.item.pauseOwner == id }),
          let edge = grid.timeEdge(NSPoint(x: earlier.frame.midX, y: earlier.frame.maxY - 1)), !edge.2,
          let live = item()?.stretches?.last else { throw CocoaError(.fileReadCorruptFile) }
    let elapsed = fixture.runtime.sessions.snapshot().elapsedMs
    grid.onCorrectTime(id, edge.1, edge.1.start, fixture.at(14, 35))
    try check("Moving the stop adds five minutes and carries the name of the pause",
              fixture.runtime.sessions.snapshot().elapsedMs == elapsed + 300000 &&
              gaps().first?.start == fixture.at(14, 35) && gaps().first?.title == "Recado")
    shell.undoLast()
    try check("Undo restores both work and pause", fixture.runtime.sessions.snapshot().elapsedMs == elapsed &&
              gaps().first?.start == pause.start && gaps().first?.title == "Recado")
    planner.onCorrectTime(id, live, fixture.at(14, 48), nil)
    try check("Delaying the live start removes three minutes without stopping",
              fixture.runtime.sessions.snapshot().elapsedMs == elapsed - 180000 && organizer.openSession?.phase == "running")
    shell.undoLast()
    try check("Undo keeps the running clock", fixture.runtime.sessions.snapshot().elapsedMs == elapsed)
    let brief = [DateInterval(start: fixture.at(9), end: fixture.at(9, 10)), DateInterval(start: fixture.at(9, 10).addingTimeInterval(30), end: fixture.at(9, 20))]
    try check("A gap under a minute is no pause", OrganizerPlan.pauses(brief).isEmpty)

    // «Empezar» on its own running block: no «sigue en curso» question, no second session.
    organizer.render()
    try check("The running block is the active one, without «Empezar»", item()?.active == true)
    shell.notify("")
    organizer.startBlock(id)
    try check("Starting the block already running asks nothing and keeps its session",
        !shell.view.notice.stringValue.contains("sigue en curso") && organizer.openSession?.id == session)

    // Google holds what is being worked in it: it is not deleted from the planner (it goes with its session, in History).
    shell.notify("")
    organizer.deleteBlock(id)
    try check("Deleting the worked block is refused and says why (no retired screen named)", service.events.contains { $0.eventID == id }
        && organizer.openSession?.id == session && shell.view.notice.stringValue.contains("ya guarda en Google lo trabajado")
        && !shell.view.notice.stringValue.contains("Historial"))
    // The pause under way is drawn from where the work stopped until now.
    try fixture.runtime.commands.pause(); set(15, 0); organizer.render()
    try check("A pause under way is drawn up to now", gaps().last?.end == fixture.at(15, 0))
    set(15, 30); organizer.render()
    try check("A long pause moves the continuation beyond the original end", gaps().last?.end == fixture.at(15, 30)
        && item()?.start == fixture.at(15, 30) && (item()?.end ?? .distantPast) > fixture.at(15, 30))
    planner.onDescribePause(id, pause.start, "Recado", "Llamada", true)
    try check("Registering work replaces just that gap and keeps the open session",
        gaps().count == 1 && planner.state.items.contains { $0.title == "Llamada" && $0.kind == .session }
        && organizer.openSession?.id == session)
    organizer.stop()
}

@MainActor private func nowDropChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, service = fixture.service, grid = organizer.screen.planner.grid
    fixture.clock.now = fixture.at(20, 10).timeIntervalSince1970 * 1000
    let block = fixture.event("Repaso", fixture.at(21), fixture.at(21, 30))
    service.events.append(block)
    fixture.window.window.setContentSize(NSSize(width: 1440, height: 900))
    organizer.render(); fixture.window.window.layoutIfNeeded(); fixture.window.window.displayIfNeeded()
    guard let frame = grid.placements.first(where: { $0.item.id == block.eventID })?.frame,
          let day = grid.geometry.dayIndex(fixture.at(21)) else { try check("The block is on the planner", false); return }
    func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: grid.convert(point, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: grid.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    // A double click in the quarter that holds now (20:00–20:15) drafts a block from this minute, not from 20:00.
    let free = NSPoint(x: frame.midX, y: grid.geometry.y(fixture.at(20, 12), day: day))
    let double = NSEvent.mouseEvent(with: .leftMouseDown, location: grid.convert(free, to: nil), modifierFlags: [], timestamp: 0,
        windowNumber: grid.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
    grid.mouseDown(with: double)
    try check("A double click on the quarter of now drafts a block from this minute", grid.composing?.start == fixture.at(20, 10))
    grid.cancel()
    // Grabbed by its middle (a quarter in) and dropped with its start where the grid reads 20:15 (it is 20:10).
    let grabbed = NSPoint(x: frame.midX, y: grid.geometry.y(fixture.at(21, 15), day: day))
    grid.mouseDown(with: mouse(.leftMouseDown, grabbed))
    let target = NSPoint(x: frame.midX, y: grid.geometry.y(fixture.at(20, 32), day: day))
    grid.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: target.x, y: target.y - 30)))
    grid.mouseDragged(with: mouse(.leftMouseDragged, target))
    grid.mouseUp(with: mouse(.leftMouseUp, target))
    let placed = service.events.first { $0.eventID == block.eventID }
    try check("A block dropped on the quarter of now starts at this minute (20:10, not 20:15), keeping its length",
        placed.map { $0.start == CalendarDates.text(fixture.at(20, 10)) && $0.end == CalendarDates.text(fixture.at(20, 40)) } == true)
    organizer.stop()
}
