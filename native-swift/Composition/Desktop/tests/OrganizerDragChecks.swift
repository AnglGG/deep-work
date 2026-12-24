import AppKit
@testable import AppShell
@testable import DesktopComposition
import CalendarDomain
@testable import PlannerUI

/// Dragging a block in a busy 3-day planner: each pointer step (layout and paint) and the drop, with Google taking
/// 300 ms to answer the write. The drop must hand the main thread back before Google answers.
@MainActor func organizerDragChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, service = fixture.service, grid = organizer.screen.planner.grid
    // A day like a real one: blocks, meetings and sessions on the three visible days.
    for day in 0..<3 {
        for hour in stride(from: 8, to: 21, by: 2) {
            let start = fixture.at(hour).addingTimeInterval(Double(day) * 86400)
            service.events.append(fixture.event("Bloque \(day)-\(hour)", start, start.addingTimeInterval(45 * 60)))
        }
    }
    let block = fixture.event("Arrastrar", fixture.at(15, 15), fixture.at(16))
    service.events.append(block)
    fixture.window.window.setContentSize(NSSize(width: 1440, height: 900))
    organizer.render(); fixture.window.window.layoutIfNeeded(); fixture.window.window.displayIfNeeded()
    guard let frame = grid.placements.first(where: { $0.item.id == block.eventID })?.frame else {
        try check("The dragged block is on the planner", false); return
    }
    func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: grid.convert(point, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: grid.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    func ms(_ work: () -> Void) -> Double { let start = CFAbsoluteTimeGetCurrent(); work(); return (CFAbsoluteTimeGetCurrent() - start) * 1000 }

    // In hours, not in points: how tall they are depends on what the day has. It lands on the next block, that makes room for it.
    let origin = NSPoint(x: frame.midX, y: frame.minY + 20), far = grid.geometry.hourHeight * 2.4
    grid.mouseDown(with: mouse(.leftMouseDown, origin))
    var steps: [Double] = []
    for step in 1...40 {
        let point = NSPoint(x: origin.x, y: origin.y + CGFloat(step) * far / 40)
        steps.append(ms { grid.mouseDragged(with: mouse(.leftMouseDragged, point)); grid.window?.displayIfNeeded() })
    }
    service.writeDelay = 0.3
    let drop = ms { grid.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: origin.x, y: origin.y + far))); grid.window?.displayIfNeeded() }
    // Also what says that the drop did not wait: with Google's answer here it would be «saved».
    try check("Pending feedback belongs to the dragged event", grid.itemViews[block.eventID]?.item.writeStatus == .pending
        && grid.itemViews[block.eventID]?.accessibilityLabel()?.contains("Guardando") == true)
    let placed = grid.placements.first { $0.item.id == block.eventID }?.item.start
    let shell = fixture.app.shell!
    let saved = spin(timeout: 3) { shell.view.notice.stringValue.hasPrefix("Bloque movido. «") }
    try check("The dropped block stays where it was dropped while Google answers", placed.map { $0 > fixture.at(15, 15) } ?? false)
    try check("Google's answer brings «Bloque movido.» with its undo («\(shell.view.notice.stringValue)», from \(placed.map { ($0.timeIntervalSince(fixture.today) / 3600) } ?? 0))", saved && shell.undoAction != nil && grid.itemViews[block.eventID]?.item.writeStatus == .saved)
    try shell.undoAction?()
    try check("«Deshacer» puts the block back", service.events.first { $0.eventID == block.eventID }?.start == block.start)
    // Google refuses: the block goes back and the reason is shown.
    organizer.render()
    service.fails = true
    let moved = service.events.first { $0.eventID == block.eventID }!
    organizer.changeBlock(block.eventID, start: fixture.at(17), end: fixture.at(17, 45))
    let reason = CocoaError(.fileWriteUnknown).localizedDescription
    let refused = spin(timeout: 3) { shell.view.notice.stringValue == reason }
    try check("A refused drop puts the block back and says why", refused
        && grid.placements.first { $0.item.id == block.eventID }?.item.start == CalendarDates.parse(moved.start))
    try check("Failure remains on the original event", grid.itemViews[block.eventID]?.item.writeStatus == .failed)
    service.fails = false
    let eventsBefore = service.events.count
    let planner = organizer.screen.planner
    planner.showDetail(block.eventID)
    guard let card = planner.card else { try check("Refused event still opens", false); return }
    try check("Recovery is available on the affected event", card.retry.isDescendant(of: card) && card.detail.canRetryMove)
    card.retry.invoke()
    planner.onRetryMove(block.eventID)
    let recovered = spin(timeout: 3) { grid.itemViews[block.eventID]?.item.writeStatus == .saved }
    try check("Retry moves the same event once and preserves undo", recovered && service.events.count == eventsBefore
        && service.events.first { $0.eventID == block.eventID }?.start == CalendarDates.text(fixture.at(17))
        && organizer.retryMoves.isEmpty && shell.undoAction != nil)
    try shell.undoAction?()
    try check("Undo after retry restores the initial time", service.events.first { $0.eventID == block.eventID }?.start == moved.start)
    service.writeDelay = 0
    let sorted = steps.sorted(), median = sorted[sorted.count / 2], worst = sorted.last!
    let report: [String: Any] = ["dragStepMedianMs": median, "dragStepMaxMs": worst, "dropMs": drop, "steps": steps]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("drag-latency.json"))
    print(String(format: "drag step median %.1f ms, max %.1f ms; drop %.1f ms", median, worst, drop))
    try check("A drag step lays out and paints within a 120 Hz frame (median under 8 ms)", inTime(median, under: 8))
    try check("The drop does not wait for Google's answer (main thread back under 100 ms)", inTime(drop, under: 100))
}
