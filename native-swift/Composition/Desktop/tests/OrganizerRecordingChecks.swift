import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
@testable import PlannerUI
@testable import AppShell

/// The failures of Ángel's recording of 16/11/2026 (20:10), each as it happened: a block with its session moved and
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
    organizer.createBlock(title: "Vulnerabilidades hardware", start: fixture.at(14, 15), end: fixture.at(14, 45), taskID: nil)
    let id = service.events.first { $0.title == "Vulnerabilidades hardware" }!.eventID
    organizer.render()
    organizer.startBlock(id)
    let session = organizer.openSession?.id
    organizer.render()
    try check("Just started (no time of its own yet), its block is already the active one, without «Empezar»",
        planner.state.items.first { $0.id == id }?.active == true)
    set(14, 25) // five minutes in: the session has time of its own and is drawn on its block
    try check("The block's session runs", session != nil && organizer.openSession.map(organizer.sessionBlock) == id)

    // Google answers each write with a new version; every next drag must send the version Google holds.
    service.versioned = true; service.writeDelay = 0.05
    func item() -> PlannerItem? { planner.state.items.first { $0.id == id } }
    func stored() -> CalendarEvent? { service.events.first { $0.eventID == id } }
    func change(_ start: Date, _ end: Date) -> Bool {
        shell.notify("")
        organizer.changeBlock(id, start: start, end: end)
        return spin(timeout: 3) { !shell.view.notice.stringValue.isEmpty } && shell.view.notice.stringValue == "Bloque movido."
    }
    let resized = change(fixture.at(14, 15), fixture.at(15, 15))
    try check("Resizing the running block to an hour is saved", resized && stored()?.end == CalendarDates.text(fixture.at(15, 15)))
    // At once after the answer, before any other render (the pulse comes each minute).
    let moved = change(fixture.at(14), fixture.at(15))
    try check("Moving it right after is no conflict: Google and the planner have the new hours", moved
        && stored().map { $0.start == CalendarDates.text(fixture.at(14)) && $0.end == CalendarDates.text(fixture.at(15)) } == true
        && item().map { $0.start == fixture.at(14) && $0.end == fixture.at(15) } == true)
    let shortened = change(fixture.at(14), fixture.at(14, 30))
    try check("Shortening it while its session runs is saved and drawn", shortened
        && stored()?.end == CalendarDates.text(fixture.at(14, 30)) && item()?.end == fixture.at(14, 30))
    service.versioned = false; service.writeDelay = 0

    // «Empezar» on its own running block: no «sigue en curso» question, no second session.
    organizer.render()
    try check("The running block is the active one, without «Empezar»", item()?.active == true)
    shell.notify("")
    organizer.startBlock(id)
    try check("Starting the block already running asks nothing and keeps its session",
        !shell.view.notice.stringValue.contains("sigue en curso") && organizer.openSession?.id == session)

    // Deleting it ends its session (the notch has nothing left running); «Deshacer» brings the block back.
    organizer.deleteBlock(id)
    try check("Deleting the running block ends its session", organizer.openSession == nil && fixture.runtime.sessions.snapshot().active == nil
        && fixture.runtime.sessions.records().contains { $0.id == session && $0.phase == "finished" })
    try check("…and says so with its undo", planner.toast?.message == "«Vulnerabilidades hardware» eliminado · sesión terminada" && shell.undoAction != nil)
    try shell.undoAction?()
    try check("«Deshacer» brings the block back", service.events.contains { $0.title == "Vulnerabilidades hardware" } && organizer.openSession == nil)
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
    try check("A double click on the quarter of now drafts a block from this minute", grid.draft?.start == fixture.at(20, 10))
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
