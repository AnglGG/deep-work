import AppKit
import TasksDomain
@testable import TasksUI

/// A fast scroll of the column as the organizer shows it (dark, beside a planner, a detail card open): a burst of
/// synthetic scroll-wheel events, with the pointer still over the column so rows pass under it (AppKit's tracking
/// areas send them mouseEntered/Exited), and a refresh in the middle. Three frames are written to the run directory.
func scrollChecks(_ root: URL, _ checks: Checks) throws {
    let screen = ScrollScreen(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
    let column = TaskColumnView(frame: NSRect(x: 14, y: 52, width: 320, height: 554), today: today, calendar: calendar)
    column.heading = "Tareas"; column.drawsEdge = false
    screen.addSubview(column)
    let window = host(screen)
    window.appearance = NSAppearance(named: .darkAqua)
    let day = (0..<3).flatMap { copy in dayItems().map { item -> TaskItem in
        var value = item; value.id += "-\(copy)"; value.parentID = value.parentID.map { $0 + "-\(copy)" }; return value } }
    column.update(items: day, today: today, states: [:])
    screen.layoutSubtreeIfNeeded()
    let clip = column.scroll.contentView
    let rest = Dictionary(uniqueKeysWithValues: column.rows.map { ($0.key, $0.value.frame) })
    let passes = column.layoutPasses
    column.update(items: day, today: today.addingTimeInterval(120), states: [:])
    try checks.check("An identical render (same tasks, two minutes later) lays nothing out and moves no frame",
                     column.layoutPasses == passes && column.rows.allSatisfy { $0.value.frame == rest[$0.key] })

    // Every row hovered alone keeps its height and moves no other row.
    var grew: [String] = [], moved = 0
    for (id, row) in column.rows {
        hover(row, true)
        if row.frame.height != rest[id]!.height { grew.append(id) }
        moved += column.rows.filter { $0.key != id && $0.value.frame != rest[$0.key]! }.count
        hover(row, false)
    }
    try checks.check("Hover never changes a row's height (\(grew.count) grew) nor moves another row (\(moved) moves)", grew.isEmpty && moved == 0)

    // The detail card of the first visible row, as a click opens it.
    let first = column.orderedRows[1]
    column.showDetail(first.item.id)
    let pointer = NSPoint(x: 160, y: 300)
    var hovered: TaskRowView?
    func followPointer() {
        let point = column.convert(pointer, to: column.document)
        let under = column.rows.values.first { $0.frame.contains(point) }
        if under !== hovered { if let hovered { hover(hovered, false) }; if let under { hover(under, true) }; hovered = under }
    }
    var target: CGFloat = 0
    func wheel(_ delta: Int32) {
        // A wheel tick dispatched to the scroll view; offscreen, AppKit's smooth scrolling lands it late or not at all,
        // so the clip is then brought to where the tick ends (as the animation would), through the same bounds change.
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)!
        event.location = window.convertPoint(toScreen: column.convert(pointer, to: nil))
        column.scroll.scrollWheel(with: NSEvent(cgEvent: event)!)
        let limit = max(0, column.document.frame.height - clip.bounds.height)
        target = min(limit, target - CGFloat(delta))
        if clip.bounds.origin.y != target { clip.scroll(to: NSPoint(x: 0, y: target)); column.scroll.reflectScrolledClipView(clip) }
        followPointer()
    }
    followPointer()
    var frames = 0, offsets: [CGFloat] = []
    for step in 0..<18 {
        wheel(-40)
        if step == 10 {
            // A refresh lands mid-scroll: the same tasks, a minute later.
            let before = clip.bounds.origin.y
            column.update(items: day, today: today.addingTimeInterval(60), states: [:])
            screen.layoutSubtreeIfNeeded()
            try checks.check("A refresh during the scroll keeps the offset (\(before) → \(clip.bounds.origin.y))", clip.bounds.origin.y == before)
        }
        if [9, 11, 17].contains(step) {
            frames += 1; offsets.append(clip.bounds.origin.y)
            try snapshot(screen, root.appendingPathComponent("tasks-fastscroll-\(frames)-dark.png"))
        }
    }
    try checks.check("The burst scrolls the list (\(offsets))", offsets.count == 3 && offsets[0] > 0 && offsets[1] > offsets[0] && offsets[2] > offsets[1])
    let heights = column.rows.filter { $0.value.frame.height != rest[$0.key]!.height }.map(\.key)
    try checks.check("After the burst every row has its resting height (\(heights.count) differ)", heights.isEmpty)
    // Nothing of the list or its card draws over the column's header (title, tabs, load).
    let header = column.convert(NSRect(x: 0, y: 0, width: column.bounds.width, height: column.headerHeight), to: screen)
    let card = column.detail.map { $0.convert($0.bounds, to: screen) }
    try checks.check("The detail card never covers the header and follows its row or closes",
                     card.map { !$0.intersects(header) && column.detailID.flatMap { column.rows[$0] }.map { row in
                         let visible = row.convert(row.bounds, to: clip).intersects(clip.bounds); return visible } ?? false } ?? true)
    let rowsOverHeader = column.rows.values.filter { row in
        let rect = row.convert(row.bounds, to: screen).intersection(column.scroll.convert(column.scroll.bounds, to: screen))
        return !rect.isEmpty && rect.intersects(header)
    }
    try checks.check("No row draws over the header", rowsOverHeader.isEmpty)
    try checks.check("Fast scroll stays hidden", !window.isVisible && !NSApp.isActive)
}

final class ScrollScreen: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { Theme.canvas.setFill(); bounds.fill() }
}
