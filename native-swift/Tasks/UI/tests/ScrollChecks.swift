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
    for dark in [false, true] { try momentumBurst(root, checks, dark: dark) }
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

/// A trackpad flick as AppKit sees it: a short gesture (scroll phase began/changed/ended) then momentum events with
/// decreasing deltas until they stop, ~16 ms apart, with the pointer still over the column and a refresh carrying a
/// changed task landing mid-momentum. One frame per event (≥ 20) goes to the run directory as
/// tasks-momentum-NN-{light,dark}.png. Between consecutive frames every row only translates, by the offset's change
/// (same x, width and height, same order), and the header's pixels never change.
/// Each event goes through the scroll view's real `scrollWheel(with:)`; offscreen (no screen, no display link)
/// AppKit's scroll animation does not always land it, so when the clip is not where the event ends it is set there
/// through the same bounds change, and the number of events AppKit moved on its own is reported in the check.
private func momentumBurst(_ root: URL, _ checks: Checks, dark: Bool) throws {
    let look = dark ? "dark" : "light"
    let screen = ScrollScreen(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
    let column = TaskColumnView(frame: NSRect(x: 14, y: 52, width: 320, height: 554), today: today, calendar: calendar)
    column.heading = "Tareas"; column.drawsEdge = false
    screen.addSubview(column)
    let window = host(screen)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let day = (0..<4).flatMap { copy in dayItems().map { item -> TaskItem in
        var value = item; value.id += "-\(copy)"; value.parentID = value.parentID.map { $0 + "-\(copy)" }; return value } }
    column.update(items: day, today: today, states: [:])
    screen.layoutSubtreeIfNeeded()
    let clip = column.scroll.contentView
    let pointer = NSPoint(x: 160, y: 300)
    TaskRowView.pointer = { _ in column.convert(pointer, to: nil) }

    // Gesture: began, changed ×3, ended; then momentum: began, continue with a 0.86 decay, end.
    var events: [(delta: Int32, phase: Int64, momentum: Int64)] = [(-24, 1, 0), (-56, 2, 0), (-64, 2, 0), (-52, 2, 0), (0, 4, 0)]
    var speed = 48.0
    events.append((Int32(-speed.rounded()), 0, 1))
    while speed > 2 { speed *= 0.86; events.append((Int32(-max(1, speed.rounded())), 0, 2)) }
    events.append((0, 0, 3))
    let refreshAt = events.firstIndex { $0.momentum == 2 }! + 4

    var target: CGFloat = 0, native = 0, moving = 0
    var changed = day
    struct Frame { let offset: CGFloat; let rows: [(id: String, frame: NSRect)]; let header: [UInt8] }
    let header = column.convert(NSRect(x: 0, y: 0, width: column.bounds.width, height: column.headerHeight), to: screen)
    func frame(_ index: Int) throws -> Frame {
        screen.layoutSubtreeIfNeeded()
        let rep = screen.bitmapImageRepForCachingDisplay(in: screen.bounds)!
        screen.cacheDisplay(in: screen.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!
            .write(to: root.appendingPathComponent(String(format: "tasks-momentum-%02d-%@.png", index, look)))
        let scale = CGFloat(rep.pixelsWide) / screen.bounds.width, bytes = rep.bitsPerPixel / 8
        var pixels: [UInt8] = []
        for y in Int(header.minY * scale)..<Int(header.maxY * scale) {
            let start = rep.bitmapData! + y * rep.bytesPerRow + Int(header.minX * scale) * bytes
            pixels += UnsafeBufferPointer(start: start, count: Int(header.width * scale) * bytes)
        }
        let rows = column.orderedRows.map { ($0.item.id, $0.convert($0.bounds, to: screen)) }
        return Frame(offset: clip.bounds.origin.y, rows: rows, header: pixels)
    }
    var frames = [try frame(0)]
    for (index, event) in events.enumerated() {
        let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: event.delta, wheel2: 0, wheel3: 0)!
        wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        wheel.setIntegerValueField(.scrollWheelEventScrollPhase, value: event.phase)
        wheel.setIntegerValueField(.scrollWheelEventMomentumPhase, value: event.momentum)
        wheel.location = window.convertPoint(toScreen: column.convert(pointer, to: nil))
        let limit = max(0, column.document.frame.height - clip.bounds.height)
        target = min(limit, target - CGFloat(event.delta))
        column.scroll.scrollWheel(with: NSEvent(cgEvent: wheel)!)
        // One frame's time for AppKit to land it, as the display would give it.
        RunLoop.current.run(until: Date().addingTimeInterval(0.016))
        if event.delta != 0 { moving += 1; if abs(clip.bounds.origin.y - target) < 0.5 { native += 1 } }
        if clip.bounds.origin.y != target { clip.scroll(to: NSPoint(x: 0, y: target)); column.scroll.reflectScrolledClipView(clip) }
        if index == refreshAt {
            if let at = changed.firstIndex(where: { $0.id == "invoice-1" }) { changed[at].title = "Enviar factura de octubre (revisada)" }
            column.update(items: changed, today: today.addingTimeInterval(60), states: [:])
        }
        frames.append(try frame(index + 1))
    }
    let deltas = zip(frames, frames.dropFirst()).map { $1.offset - $0.offset }
    let momentum = Array(deltas[(events.firstIndex { $0.momentum == 1 }!)...].filter { $0 > 0 })
    try checks.check("\(look): momentum burst: \(frames.count) frames, the gesture then a decaying glide (\(deltas.map { Int($0) }))",
        frames.count >= 20 && deltas.allSatisfy { $0 >= 0 } && momentum.count >= 10 && zip(momentum, momentum.dropFirst()).allSatisfy { $0.0 >= $0.1 })
    var broken: [String] = []
    for (step, (before, after)) in zip(frames, frames.dropFirst()).enumerated() {
        let shift = after.offset - before.offset
        let order = before.rows.map(\.id) == after.rows.map(\.id)
        let old = Dictionary(uniqueKeysWithValues: before.rows.map { ($0.id, $0.frame) })
        let moved = after.rows.filter { row in
            guard let was = old[row.id] else { return true }
            return abs(row.frame.minY - (was.minY - shift)) > 0.01 || row.frame.minX != was.minX || row.frame.width != was.width
                || (row.frame.height != was.height && row.id != "invoice-1")
        }
        if !order { broken.append("\(step): order") }
        if !moved.isEmpty { broken.append("\(step): \(moved.map(\.id))") }
        if after.header != frames[0].header { broken.append("\(step): header pixels") }
    }
    try checks.check("\(look): across consecutive frames rows only translate by the offset's change, keep their order and height, and the header's pixels never change (\(broken))",
        broken.isEmpty)
    try checks.check("\(look): the refresh mid-momentum brings the changed title in place", column.rows["invoice-1"]?.item.title.hasSuffix("(revisada)") == true)
    try checks.check("\(look): scroll events go through the real scrollWheel path (AppKit moved \(native) of \(moving) on its own offscreen; the rest the clip was set to)",
        moving >= 20)
    RunLoop.current.run(until: Date().addingTimeInterval(TaskColumnView.hoverSettle + 0.1))
    try checks.check("\(look): momentum burst stays hidden", !window.isVisible && !NSApp.isActive)
}

final class ScrollScreen: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { Theme.canvas.setFill(); bounds.fill() }
}
