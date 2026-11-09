import AppKit
@testable import DesktopComposition
@testable import PlannerUI
import TasksDomain
import ActivityDomain
import CalendarDomain

/// Changing the planner's range with a real-sized load: 100 sessions, 150 tasks, 80 blocks and ten days of iPhone use
/// (≈750 a day, as Ángel's activity file). Before 09/11/2026 «Semana» took 1.9–3.3 s on the main thread.
@MainActor func organizerSwitchingChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let directory = root.appendingPathComponent("load")
    try seedLatency(directory.appendingPathComponent("state"), count: 100)
    let base = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: Clock().now / 1000))
    let tasks = (0..<150).map { i in
        TaskItem(origin: .todoist, originID: "t\(i)", title: "Tarea \(i)", project: ["Universidad", "CutMax", "Personal"][i % 3],
                 due: i % 5 == 0 ? nil : TaskDue(date: OrganizerFixture.day(base, i % 9 - 3)), estimateMinutes: [15, 30, 60][i % 3], version: "v1")
    }
    let usage = (0..<7500).map { i -> UsageInterval in
        let start = base.addingTimeInterval(Double(-9 + i / 750) * 86400 + 8 * 3600 + Double(i % 750) * 60)
        return UsageInterval(device: .iphone, bundleID: "app.\(i % 30)", start: start, end: start.addingTimeInterval(Double(20 + i % 70)))
    }
    let fixture = try OrganizerFixture(directory, tasks: tasks, usage: usage)
    try check("Switching fixture starts", try fixture.start())
    defer { fixture.app.shell.stop() }
    fixture.service.events = (0..<80).map { i in
        let start = Calendar.current.date(bySettingHour: 8 + i % 11, minute: 0, second: 0,
            of: Calendar.current.date(byAdding: .day, value: i % 10 - 4, to: base)!)!
        return fixture.event("Bloque \(i)", start, start.addingTimeInterval(2700))
    }
    let organizer = fixture.organizer, planner = organizer.screen.planner
    fixture.app.shell.view.frame.size = NSSize(width: 1440, height: 900)
    fixture.app.shell.navigate(.calendar)
    organizer.render()
    _ = spin(timeout: 2) { !organizer.refreshing }

    // The indexed clip gives the same intervals, in the same order, as clipping every interval.
    let phone = organizer.reading.usage.filter { $0.device == .iphone }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
    let index = OrganizerPlan.IntervalIndex(phone)
    let ranges = (0..<200).map { i in DateInterval(start: base.addingTimeInterval(Double(i * 997 % 86400) - 3600), duration: Double(i % 7) * 900) }
    try check("Indexed iPhone clip matches the full clip", ranges.allSatisfy { index.clip($0) == OrganizerPlan.clip(phone, $0) })

    // Best of three attempts, each from the same starting range: a busy machine can stall one attempt, while the
    // regression this guards against took seconds on every attempt.
    var slowest = 0.0
    let steps: [(String, () -> Void, () -> Void)] = [
        ("Semana", { planner.select(.threeDays) }, { planner.select(.week) }),
        ("Semana ›", { planner.select(.week); planner.goToToday() }, { planner.step(1) }),
        ("Semana ‹", { planner.select(.week); planner.goToToday(); planner.step(1) }, { planner.step(-1) }),
        ("Día", { planner.select(.week) }, { planner.select(.day) }),
        ("3 días", { planner.select(.day) }, { planner.select(.threeDays) })]
    for (name, prepare, action) in steps {
        var best = Double.infinity
        for _ in 0..<3 {
            prepare(); _ = spin(timeout: 0.05) { false } // the usage of the prepared range arrives and renders again
            let start = ProcessInfo.processInfo.systemUptime
            action()
            best = min(best, ProcessInfo.processInfo.systemUptime - start)
            _ = spin(timeout: 0.05) { false }
        }
        slowest = max(slowest, best)
        try check("\(name) answers within 250 ms with a real-sized load (best of 3: \(Int(best * 1000)) ms)", best < 0.25)
    }
    planner.select(.week); _ = spin(timeout: 0.05) { false }
    let range = organizer.visibleRange(), now = organizer.now()
    let reading = organizer.read(range)
    let shared = OrganizerPlan.figures(reading, range: range, now: now, completed: 0, planned: OrganizerPlan.items(reading, now: now))
    try check("Week figures from the render's items equal figures read again",
        shared == OrganizerPlan.figures(reading, range: range, now: now, completed: 0) && shared.deepPlanned > 0)
    try plannerDragChecks(fixture, base: base, check)
    try check("Switching fixture never presents or activates", !fixture.window.window.isVisible && !NSApp.isActive && slowest > 0)
}

/// Dragging a block's edge, moving it and drawing a new one on the same real-sized week. Before 09/11/2026 every mouse
/// event laid out and redrew the whole grid (≈8 ms each, ≈950 ms for 120 events), and a drop rendered the planner
/// two or three times (110–145 ms) before the write's result showed.
@MainActor func plannerDragChecks(_ fixture: OrganizerFixture, base: Date, _ check: (String, Bool) throws -> Void) throws {
    let organizer = fixture.organizer, grid = organizer.screen.planner.grid, window = fixture.window.window
    let content = window.contentView!
    content.layoutSubtreeIfNeeded(); content.displayIfNeeded()
    func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: grid.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
    }
    let hour = grid.geometry.y(hour: 1) - grid.geometry.y(hour: 0)
    /// 120 drag events over `dy` points: each one through the window's layout and display, as the next frame.
    func drag(from: NSPoint, dy: CGFloat) -> (frames: Double, drop: Double) {
        grid.mouseDown(with: event(.leftMouseDown, from))
        let start = ProcessInfo.processInfo.systemUptime
        for step in 1...120 {
            grid.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: from.x, y: from.y + dy * CGFloat(step) / 120)))
            content.layoutSubtreeIfNeeded(); content.displayIfNeeded()
        }
        let dropped = ProcessInfo.processInfo.systemUptime
        grid.mouseUp(with: event(.leftMouseUp, NSPoint(x: from.x, y: from.y + dy)))
        content.layoutSubtreeIfNeeded(); content.displayIfNeeded()
        let end = ProcessInfo.processInfo.systemUptime
        return (dropped - start, end - dropped)
    }
    func todayBlock(_ id: String? = nil) -> PlannerPlacement? {
        grid.placements.first { $0.item.kind == .block && $0.item.editable && ($0.item.id == id || id == nil && Calendar.current.isDate($0.item.start, inSameDayAs: base) && $0.frame.height >= 30) }
    }
    guard let resized = todayBlock() else { return try check("Drag fixture has an editable block today", false) }
    let id = resized.item.id, oldEnd = resized.item.end
    let resize = drag(from: NSPoint(x: resized.frame.midX, y: resized.frame.maxY - 2), dy: hour * 1.5)
    let saved = fixture.service.events.first { $0.eventID == id }.flatMap { CalendarDates.parse($0.end) }
    try check("Resizing a block's end by an hour and a half writes the new end",
        saved == oldEnd.addingTimeInterval(5400) && todayBlock(id)?.item.end == oldEnd.addingTimeInterval(5400))
    try check("120 resize events draw within 150 ms with a real-sized week (took \(Int(resize.frames * 1000)) ms)", resize.frames < 0.15)
    try check("Dropping a resized block shows it within 100 ms (took \(Int(resize.drop * 1000)) ms)", resize.drop < 0.1)
    guard let moved = todayBlock(id) else { return try check("Resized block stays on the planner", false) }
    let oldStart = moved.item.start, grab = NSPoint(x: moved.frame.minX + 4, y: moved.frame.midY)
    try check("The move grabs the resized block (\(grid.placement(at: grab)?.item.title ?? "nothing"))", grid.placement(at: grab)?.item.id == id)
    let move = drag(from: grab, dy: -hour)
    try check("Moving a block up an hour writes the new start", todayBlock(id)?.item.start == oldStart.addingTimeInterval(-3600))
    try check("120 move events draw within 150 ms with a real-sized week (took \(Int(move.frames * 1000)) ms)", move.frames < 0.15)
    let column = grid.geometry.columnX(grid.geometry.dayIndex(base)!) + 20
    let create = drag(from: NSPoint(x: column, y: grid.geometry.y(hour: 5.1)), dy: hour * 1.5)
    try check("Drawing a new block opens its title draft", grid.draft != nil)
    try check("120 create events draw within 150 ms with a real-sized week (took \(Int(create.frames * 1000)) ms)", create.frames < 0.15)
    grid.cancel()
}
