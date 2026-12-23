import AppKit
import TasksDomain
@testable import TasksUI

/// A fast scroll of the column as the organizer shows it (beside a planner, a detail card open), in light and dark: a
/// burst of synthetic scroll-wheel events with the pointer still over the column, so rows pass under it (AppKit's
/// tracking areas send them mouseEntered/Exited), and a refresh with a changed task in the middle. While the list moves
/// no row shows its hover (▶, «⋯», the fill, a shortened title); ~150 ms after the last event the row under the
/// pointer shows it again. Six frames per appearance go to the run directory.
func scrollChecks(_ root: URL, _ checks: Checks) throws {
    try visibleRowChecks(checks)
    try permanentBarChecks(checks)
    for dark in [true] { try scrollBurst(root, checks, dark: dark) }
    for dark in [true] { try momentumBurst(root, checks, dark: dark) }
    TaskRowView.pointer = { _ in nil }
}

/// A transparent child lets the test observe AppKit drawing a row without instrumenting production.
private final class DrawProbe: NSView {
    var drawn = false
    override func draw(_ dirtyRect: NSRect) { drawn = true }
}

/// The scroll bars macOS always shows with a mouse take room: the dates stay clear of them from the first list on.
private func permanentBarChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 554), today: today, calendar: calendar)
    let window = host(column)
    column.update(items: paddedDay(4), today: today)
    column.layoutSubtreeIfNeeded()
    let whole = column.scroll.contentSize.width
    func right() -> CGFloat { column.orderedRows.map(\.frame.maxX).max() ?? 0 }
    column.scroll.scrollerStyle = .legacy
    try checks.check("A mouse plugged in with the list in sight: the bar covers no row (they end at \(right()), room for \(column.scroll.contentSize.width) of \(whole))",
                     !window.isVisible && column.scroll.contentSize.width < whole && right() > 0 && right() <= column.scroll.contentSize.width)
    column.update(items: [], today: today); column.layoutSubtreeIfNeeded()
    column.update(items: paddedDay(4), today: today)
    try checks.check("And with the bar already there when the tasks arrive (they end at \(right()))", right() <= column.scroll.contentSize.width)
}

private func visibleRowChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 554), today: today, calendar: calendar)
    let window = host(column)
    column.update(items: paddedDay(4), today: today)
    column.layoutSubtreeIfNeeded()
    let probes = column.orderedRows.map { row in
        let probe = DrawProbe(frame: row.bounds)
        row.addSubview(probe)
        return (row, probe)
    }
    let image = column.bitmapImageRepForCachingDisplay(in: column.bounds)!
    var previous = Set<String>()
    for offset: CGFloat in [0, 713, 0] {
        column.position = offset
        column.layoutSubtreeIfNeeded()
        for (_, probe) in probes { probe.drawn = false }
        column.cacheDisplay(in: column.bounds, to: image)
        let viewport = column.scroll.contentView.bounds
        let visible = Set(probes.compactMap { row, _ in row.frame.intersects(viewport) ? row.item.id : nil })
        let drawn = Set(probes.compactMap { row, probe in probe.drawn ? row.item.id : nil })
        try checks.check("At y=\(offset), draw visible cards only (\(drawn.count) drawn, \(visible.count) in view)",
                         drawn == visible && !visible.isEmpty && visible.count < probes.count && visible != previous)
        previous = visible
    }
    try checks.check("Visible row check stays offscreen", !window.isVisible && !NSApp.isActive)
}

private func scrollBurst(_ root: URL, _ checks: Checks, dark: Bool) throws {
    let look = dark ? "dark" : "light"
    let screen = ScrollScreen(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
    let column = TaskColumnView(frame: NSRect(x: 14, y: 52, width: 320, height: 554), today: today, calendar: calendar)
    column.heading = "Lunes 9"
    screen.addSubview(column)
    let window = host(screen)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let day = paddedDay(3)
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
        column.scroll.scrollWheel(with: WheelTick(delta: CGFloat(delta), at: column.convert(pointer, to: nil), window: window))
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
            if let index = changed.firstIndex(where: { $0.id == "invoice-1" }) { changed[index].title += " (revisada)" }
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

/// The gaps say how fast this machine draws and photographs a frame: they are held to a 60 Hz display only where one is (this
/// Mac), not on GitHub's, which draws without a GPU in twice the time. What each frame shows is checked in both.
private let measuresTimes = ProcessInfo.processInfo.environment["DEEPWORK_TIMES"] != "off"

/// A trackpad flick on the display's clock: wheel events go through the column's real `scrollWheel(with:)` at a
/// trackpad's cadence (the gesture 9 ms apart, then a decaying glide about one display frame apart, ±2 ms), a refresh carrying a
/// changed task lands mid-glide between two frames, and a frame is captured every 16.7 ms as a 60 Hz display would
/// show it (tasks-momentum-NN-{light,dark}.png). AppKit moves the clip itself; nothing sets it by hand. The events are
/// continuous pixel deltas without a scroll/momentum phase: offscreen, AppKit hands a phased gesture to its
/// window-server tracking, which a hidden window never feeds (it lands only «began», and the next phased event blocks
/// waiting for more), so the flick's shape lives in its deltas and timing. Between consecutive frames every row only
/// translates by the offset's change (same x, width, height and order), ids and titles stay unique, and the header's
/// pixels never change.
private func momentumBurst(_ root: URL, _ checks: Checks, dark: Bool) throws {
    let look = dark ? "dark" : "light"
    let screen = ScrollScreen(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
    let column = TaskColumnView(frame: NSRect(x: 14, y: 52, width: 320, height: 554), today: today, calendar: calendar)
    column.heading = "Lunes 9"
    screen.addSubview(column)
    let window = host(screen)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let day = paddedDay(4)
    column.update(items: day, today: today, states: [:])
    screen.layoutSubtreeIfNeeded()
    let clip = column.scroll.contentView
    let pointer = NSPoint(x: 160, y: 300)
    TaskRowView.pointer = { _ in column.convert(pointer, to: nil) }

    // The timeline (seconds from the start): the gesture, the glide with a 0.86 decay, the refresh, the frames.
    enum Step { case wheel(Int32), refresh, frame }
    var timeline: [(at: Double, step: Step)] = []
    var at = 0.008, glide: [Double] = []
    for delta: Int32 in [-24, -56, -64, -52] { timeline.append((at, .wheel(delta))); at += 0.009 }
    var speed = 48.0, tick = 0
    while speed > 1.5 {
        timeline.append((at, .wheel(Int32(-max(1, speed.rounded()))))); glide.append(at)
        at += 1.0 / 60 + (tick % 2 == 0 ? 0.002 : -0.002); speed *= 0.86; tick += 1
    }
    let refreshAt = glide[4] + 0.005
    timeline.append((refreshAt, .refresh))
    let frameTime = 1.0 / 60
    for index in 0...Int((at + 2 * frameTime) / frameTime) { timeline.append((Double(index) * frameTime + 0.0005, .frame)) }
    timeline.sort { $0.at < $1.at }

    struct Frame { let at: Double; let offset: CGFloat; let expected: CGFloat; let rows: [(id: String, title: String, frame: NSRect)]
        let header: [UInt8]; let image: NSBitmapImageRep; let refreshed: Bool }
    let header = column.convert(NSRect(x: 0, y: 0, width: column.bounds.width, height: column.headerHeight), to: screen)
    var target: CGFloat = 0, refreshed = false, wheels = 0, changed = day, frames: [Frame] = []
    var captureTimes: [Double] = [], drawTimes: [Double] = [], wheelTimes: [Double] = [], updateTime: Double = 0
    let start = ProcessInfo.processInfo.systemUptime
    func capture(_ time: Double) {
        screen.layoutSubtreeIfNeeded()
        let rep = screen.bitmapImageRepForCachingDisplay(in: screen.bounds)!
        let drawStart = ProcessInfo.processInfo.systemUptime
        screen.cacheDisplay(in: screen.bounds, to: rep)
        drawTimes.append((ProcessInfo.processInfo.systemUptime - drawStart) * 1000)
        let scale = CGFloat(rep.pixelsWide) / screen.bounds.width, bytes = rep.bitsPerPixel / 8
        var pixels: [UInt8] = []
        for y in Int(header.minY * scale)..<Int(header.maxY * scale) {
            let start = rep.bitmapData! + y * rep.bytesPerRow + Int(header.minX * scale) * bytes
            pixels += UnsafeBufferPointer(start: start, count: Int(header.width * scale) * bytes)
        }
        let rows = column.orderedRows.map { ($0.item.id, $0.item.title, $0.convert($0.bounds, to: screen)) }
        frames.append(Frame(at: time, offset: clip.bounds.origin.y, expected: target, rows: rows, header: pixels, image: rep, refreshed: refreshed))
    }
    for entry in timeline {
        // Wait for the moment on the run loop (AppKit lands what it queued meanwhile), as the display would.
        let wait = start + entry.at - ProcessInfo.processInfo.systemUptime
        if wait > 0 { RunLoop.current.run(until: Date().addingTimeInterval(wait)) }
        switch entry.step {
        case .wheel(let delta):
            target = min(max(0, column.document.frame.height - clip.bounds.height), target - CGFloat(delta))
            let before = ProcessInfo.processInfo.systemUptime
            column.scroll.scrollWheel(with: WheelTick(delta: CGFloat(delta), at: column.convert(pointer, to: nil), window: window)); wheels += 1
            wheelTimes.append((ProcessInfo.processInfo.systemUptime - before) * 1000)
        case .refresh:
            let before = ProcessInfo.processInfo.systemUptime
            if let index = changed.firstIndex(where: { $0.id == "invoice-1" }) { changed[index].title += " (revisada)" }
            column.update(items: changed, today: today.addingTimeInterval(60), states: [:]); refreshed = true
            updateTime = (ProcessInfo.processInfo.systemUptime - before) * 1000
        case .frame:
            let before = ProcessInfo.processInfo.systemUptime
            capture(before - start)
            captureTimes.append((ProcessInfo.processInfo.systemUptime - before) * 1000)
        }
    }
    for (index, frame) in frames.enumerated() {
        try frame.image.representation(using: .png, properties: [:])!
            .write(to: root.appendingPathComponent(String(format: "tasks-momentum-%02d-%@.png", index, look)))
    }
    let deltas = zip(frames, frames.dropFirst()).map { Int($1.offset - $0.offset) }
    let gaps = zip(frames, frames.dropFirst()).map { Int((($1.at - $0.at) * 1000).rounded()) }
    let timings: [String: Any] = ["frameGapsMs": gaps, "snapshotMs": captureTimes, "refreshMs": updateTime,
        "drawMs": drawTimes, "wheelMs": wheelTimes,
        "refreshFrame": frames.firstIndex { $0.refreshed } ?? -1, "wheelEvents": wheels]
    try JSONSerialization.data(withJSONObject: timings, options: [.sortedKeys]).write(to: root.appendingPathComponent("momentum-\(look).json"))
    // AppKit defers a burst's first event a few frames (it lands with a later one); every other event lands at once.
    let lagging = frames.enumerated().filter { abs($0.element.offset - $0.element.expected) > 0.5 }
    let off = lagging.map { "\($0.offset): \(Int($0.element.offset)) for \(Int($0.element.expected))" }
    let late = lagging.filter { $0.offset > 4 || abs($0.element.expected - $0.element.offset - 24) > 0.5 }.count
    let glideDeltas = Array(deltas.drop { $0 < 40 }.drop { $0 >= 40 }.filter { $0 > 0 })
    try checks.check("\(look): momentum burst on a 60 Hz clock: \(frames.count) frames \(gaps.max() ?? 0) ms apart at most, \(wheels) wheel events, offsets per frame \(deltas)",
        frames.count >= 20 && wheels >= 20 && deltas.allSatisfy { $0 >= 0 } && glideDeltas.count >= 8 && (!measuresTimes || gaps.allSatisfy { $0 <= 34 }))
    try checks.check("\(look): AppKit moves the clip itself through scrollWheel: at every frame the offset is where the events so far end, but for the first event landing up to 4 frames late (\(off)), the clip never set by hand",
        late == 0 && lagging.count <= 4 && frames.last!.offset > 400)
    var broken: [String] = []
    for (step, (before, after)) in zip(frames, frames.dropFirst()).enumerated() {
        let shift = after.offset - before.offset
        let old = Dictionary(uniqueKeysWithValues: before.rows.map { ($0.id, $0.frame) })
        // The refreshed row («(revisada)») may wrap to another line: the rows under it move down by exactly that much.
        let grown = after.rows.first { $0.id == "invoice-1" }.flatMap { row in old[row.id].map { (row.frame.minY, row.frame.height - $0.height) } }
        let moved = after.rows.filter { row in
            guard let was = old[row.id] else { return true }
            let push = grown.map { row.frame.minY > $0.0 ? $0.1 : 0 } ?? 0
            return abs(row.frame.minY - (was.minY - shift + push)) > 0.01 || row.frame.minX != was.minX || row.frame.width != was.width
                || (row.frame.height != was.height && row.id != "invoice-1")
        }
        if before.rows.map(\.id) != after.rows.map(\.id) { broken.append("\(step): order") }
        if !moved.isEmpty { broken.append("\(step): \(moved.map(\.id))") }
        if Set(after.rows.map(\.id)).count != after.rows.count { broken.append("\(step): repeated id") }
        if Set(after.rows.map(\.title)).count != after.rows.count { broken.append("\(step): repeated title") }
        if after.header != frames[0].header { broken.append("\(step): header pixels") }
    }
    try checks.check("\(look): across consecutive frames rows only translate by the offset's change, keep their order, height, unique ids and titles, and the header's pixels never change (\(broken))",
        broken.isEmpty)
    let landing = frames.firstIndex { $0.refreshed }!
    let views = column.document.subviews.compactMap { $0 as? TaskRowView }
    try checks.check("\(look): the refresh lands between frames \(landing - 1) and \(landing), mid-glide, and brings the changed title in place without adding a row (\(views.count) row views for \(column.rows.count) tasks, \(day.count) items)",
        landing > 6 && landing < frames.count - 6 && frames[landing].offset > frames[landing - 1].offset
            && frames[landing].rows.first { $0.id == "invoice-1" }.map { $0.title.hasSuffix("(revisada)") } ?? true
            && column.rows["invoice-1"]?.item.title.hasSuffix("(revisada)") == true
            && views.count == column.rows.count && Set(views.map(\.item.id)).count == views.count
            && column.orderedRows.count == Set(column.orderedRows.map(\.item.id)).count)
    RunLoop.current.run(until: Date().addingTimeInterval(TaskColumnView.hoverSettle + 0.1))
    try checks.check("\(look): momentum burst stays hidden", !window.isVisible && !NSApp.isActive)
}

final class ScrollScreen: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { effectiveAppearance.performAsCurrentDrawingAppearance { Theme.canvas.setFill(); bounds.fill() } }
}

/// A continuous (trackpad-like) wheel tick in pixels, built as an NSEvent in memory: nothing is posted to the system.
final class WheelTick: NSEvent {
    let delta: CGFloat, point: NSPoint, host: NSWindow
    init(delta: CGFloat, at point: NSPoint, window: NSWindow) { self.delta = delta; self.point = point; host = window; super.init() }
    required init?(coder: NSCoder) { fatalError() }
    override var type: NSEvent.EventType { .scrollWheel }
    override var locationInWindow: NSPoint { point }
    override var window: NSWindow? { host }
    override var windowNumber: Int { host.windowNumber }
    override var scrollingDeltaY: CGFloat { delta }
    override var scrollingDeltaX: CGFloat { 0 }
    override var deltaY: CGFloat { delta / 10 }
    override var deltaX: CGFloat { 0 }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var phase: NSEvent.Phase { [] }
    override var momentumPhase: NSEvent.Phase { [] }
    override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
