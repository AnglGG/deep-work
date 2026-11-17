import AppKit
import TasksDomain
@testable import TasksUI

/// A fast scroll of the column as the organizer shows it (beside a planner, a detail card open), in light and dark: a
/// burst of synthetic scroll-wheel events with the pointer still over the column, so rows pass under it (AppKit's
/// tracking areas send them mouseEntered/Exited), and a refresh with a changed task in the middle. While the list moves
/// no row shows its hover (▶, «⋯», the fill, a shortened title); ~150 ms after the last event the row under the
/// pointer shows it again. Six frames per appearance go to the run directory.
func scrollChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] { try scrollBurst(root, checks, dark: dark) }
    TaskRowView.pointer = { _ in nil }
}

private func scrollBurst(_ root: URL, _ checks: Checks, dark: Bool) throws {
    let look = dark ? "dark" : "light"
    let screen = ScrollScreen(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
    let column = TaskColumnView(frame: NSRect(x: 14, y: 52, width: 320, height: 554), today: today, calendar: calendar)
    column.heading = "Tareas"; column.drawsEdge = false
    screen.addSubview(column)
    let window = host(screen)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let day = (0..<3).flatMap { copy in dayItems().map { item -> TaskItem in
        var value = item; value.id += "-\(copy)"; value.parentID = value.parentID.map { $0 + "-\(copy)" }; return value } }
    column.update(items: day, today: today, states: [:])
    screen.layoutSubtreeIfNeeded()
    let clip = column.scroll.contentView
    let rest = Dictionary(uniqueKeysWithValues: column.rows.map { ($0.key, $0.value.frame) })
    let passes = column.layoutPasses
    column.update(items: day, today: today.addingTimeInterval(120), states: [:])
    try checks.check("\(look): an identical render (same tasks, two minutes later) lays nothing out and moves no frame",
                     column.layoutPasses == passes && column.rows.allSatisfy { $0.value.frame == rest[$0.key] })
    try checks.check("\(look): at rest the header has no fade", column.edge.isHidden)

    // Every row hovered alone keeps its height and moves no other row.
    var grew: [String] = [], moved = 0
    for (id, row) in column.rows {
        hover(row, true)
        if row.frame.height != rest[id]!.height { grew.append(id) }
        moved += column.rows.filter { $0.key != id && $0.value.frame != rest[$0.key]! }.count
        hover(row, false)
    }
    try checks.check("\(look): hover never changes a row's height (\(grew.count) grew) nor moves another row (\(moved) moves)", grew.isEmpty && moved == 0)

    // The detail card of the first visible row, as a click opens it.
    let first = column.orderedRows[1]
    column.showDetail(first.item.id)
    let pointer = NSPoint(x: 160, y: 300)
    TaskRowView.pointer = { _ in column.convert(pointer, to: nil) }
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
    var frames = 0, offsets: [CGFloat] = [], hopped: [String] = [], shortened: [String] = []
    let widths = Dictionary(uniqueKeysWithValues: column.rows.map { ($0.key, $0.value.textWidth) })
    var changed = day
    for step in 0..<18 {
        wheel(-40)
        // Ticks 12 ms apart: well inside the settle time, as a trackpad flick.
        RunLoop.current.run(until: Date().addingTimeInterval(0.012))
        hopped += column.rows.values.filter { !$0.playButton.isHidden || !$0.moreButton.isHidden || $0.showsHover }.map(\.item.id)
        shortened += column.rows.filter { entry in widths[entry.key].map { entry.value.textWidth < $0 } ?? false }.map(\.key)
        if step == 8 {
            // A refresh lands mid-scroll with one task changed (its title, as a sync would bring it).
            let before = clip.bounds.origin.y
            if let index = changed.firstIndex(where: { $0.id == "invoice-1" }) { changed[index].title = "Enviar factura de octubre (revisada)" }
            column.update(items: changed, today: today.addingTimeInterval(60), states: [:])
            screen.layoutSubtreeIfNeeded()
            try checks.check("\(look): a refresh with a changed task during the scroll keeps the offset (\(before) → \(clip.bounds.origin.y))",
                             clip.bounds.origin.y == before && column.rows["invoice-1"]?.item.title.hasSuffix("(revisada)") == true)
        }
        if [3, 6, 8, 9, 12, 17].contains(step) {
            frames += 1; offsets.append(clip.bounds.origin.y)
            try snapshot(screen, root.appendingPathComponent("tasks-fastscroll-\(frames)-\(look).png"))
        }
    }
    try checks.check("\(look): the burst scrolls the list over \(frames) frames (\(offsets))",
                     frames >= 5 && zip(offsets, offsets.dropFirst()).allSatisfy { $0.0 <= $0.1 } && offsets.last! > offsets.first!)
    try checks.check("\(look): while it scrolls no row shows ▶, «⋯» or its hover (\(Set(hopped).count) did)", hopped.isEmpty)
    try checks.check("\(look): …and no title shortens (\(Set(shortened).count) did)", shortened.isEmpty)
    try checks.check("\(look): the header fades over the scrolled rows", !column.edge.isHidden && column.edge.strength == 1
                     && column.edge.frame.minY == column.headerHeight)
    RunLoop.current.run(until: Date().addingTimeInterval(TaskColumnView.hoverSettle + 0.1))
    let under = hovered
    try checks.check("\(look): ~150 ms after the last tick the row under the pointer shows its hover again",
                     !column.scrolling && (under.map { $0.showsHover && !$0.moreButton.isHidden } ?? true)
                         && column.rows.values.filter(\.showsHover).count == (under == nil ? 0 : 1))
    try snapshot(screen, root.appendingPathComponent("tasks-fastscroll-settled-\(look).png"))
    let heights = column.rows.filter { $0.value.frame.height != rest[$0.key]!.height && $0.key != "invoice-1" }.map(\.key)
    try checks.check("\(look): after the burst every row has its resting height (\(heights.count) differ)", heights.isEmpty)
    // Nothing of the list or its card draws over the column's header (title, tabs, load).
    let header = column.convert(NSRect(x: 0, y: 0, width: column.bounds.width, height: column.headerHeight), to: screen)
    let card = column.detail.map { $0.convert($0.bounds, to: screen) }
    try checks.check("\(look): the detail card never covers the header and follows its row or closes",
                     card.map { !$0.intersects(header) && column.detailID.flatMap { column.rows[$0] }.map { row in
                         let visible = row.convert(row.bounds, to: clip).intersects(clip.bounds); return visible } ?? false } ?? true)
    let rowsOverHeader = column.rows.values.filter { row in
        let rect = row.convert(row.bounds, to: screen).intersection(column.scroll.convert(column.scroll.bounds, to: screen))
        return !rect.isEmpty && rect.intersects(header)
    }
    try checks.check("\(look): no row draws over the header", rowsOverHeader.isEmpty)
    column.closeDetail()
    try checks.check("\(look): fast scroll stays hidden", !window.isVisible && !NSApp.isActive)
}

final class ScrollScreen: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { Theme.canvas.setFill(); bounds.fill() }
}
