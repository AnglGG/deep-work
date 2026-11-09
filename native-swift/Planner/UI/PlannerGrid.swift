import AppKit

/// The round routine check: a 24 px hit area around a 16 px circle (filled with ✓ when done).
final class PlannerIconButton: NSButton {
    var done = false { didSet { needsDisplay = true } }
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var handler: () -> Void = {}
    override var acceptsFirstResponder: Bool { false }
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; target = self; action = #selector(invoke); focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
        if done {
            palette.foreground.setFill(); NSBezierPath(ovalIn: circle).fill()
            let font = NSFont.systemFont(ofSize: 9), mark = "✓" as NSString
            let size = mark.size(withAttributes: [.font: font])
            mark.draw(at: NSPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2), withAttributes: [.font: font, .foregroundColor: palette.onForeground])
        } else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.5
            palette.check.setStroke(); ring.stroke()
        }
    }
}

/// «▶ Empezar», shown on the hovered block; a round ▶ alone when the box is too narrow for the words.
final class PlannerStartButton: NSButton {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var compact = false { didSet { needsDisplay = true } }
    var handler: () -> Void = {}
    static let font = NSFont.systemFont(ofSize: 11, weight: .semibold), text = "▶ Empezar"
    static var width: CGFloat { PlannerText.width(text, font) + 20 }
    static func width(room: CGFloat) -> (width: CGFloat, compact: Bool) { room >= width ? (width, false) : (24, true) }
    override var acceptsFirstResponder: Bool { false }
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; target = self; action = #selector(invoke); focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override func draw(_ dirtyRect: NSRect) {
        palette.foreground.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        let text = compact ? "▶" : Self.text
        PlannerText.draw(text, x: compact ? (bounds.width - PlannerText.width(text, Self.font)) / 2 : 10, top: 0, height: bounds.height, font: Self.font, color: palette.onForeground)
    }
}

/// One planned box (or an unplanned session's fill). The body lets mouse events through to the grid (move,
/// resize); only its buttons take clicks.
final class PlannerItemView: NSView {
    var placement: PlannerPlacement { didSet { refresh() } }
    var palette: PlannerPalette { didSet { play?.palette = palette; check?.palette = palette; needsDisplay = true } }
    var now: Date, calendar: Calendar
    var hovered = false { didSet { if hovered != oldValue { refreshPlay(); needsDisplay = true } } }
    let play: PlannerStartButton?, check: PlannerIconButton?
    var onStart: (String) -> Void = { _ in }, onToggle: (String) -> Void = { _ in }
    override var isFlipped: Bool { true }
    var item: PlannerItem { placement.item }
    var startable: Bool { item.kind == .block && !item.done && !item.active }

    init(_ placement: PlannerPlacement, palette: PlannerPalette, now: Date, calendar: Calendar) {
        self.placement = placement; self.palette = palette; self.now = now; self.calendar = calendar
        play = placement.item.kind == .block ? PlannerStartButton() : nil
        check = placement.item.kind == .routine ? PlannerIconButton() : nil
        super.init(frame: placement.frame)
        for button in [play, check].compactMap({ $0 }) as [NSButton] { addSubview(button) }
        play?.palette = palette; check?.palette = palette
        play?.isHidden = true
        play?.handler = { [weak self] in self?.start() }
        check?.handler = { [weak self] in self.map { $0.onToggle($0.item.id) } }
        setAccessibilityElement(true)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func start() { onStart(item.id) }
    func refreshPlay() { play?.isHidden = !(hovered && startable) }

    var border: CGFloat { item.kind == .proposal || item.active ? 1.5 : 1 }
    var sub: (text: String, explicit: Bool) { PlannerText.sub(item, now: now, calendar: calendar) }

    func refresh() {
        frame = placement.frame
        alphaValue = item.dimmed ? 0.35 : 1
        let full = PlannerText.full(item, now: now, calendar: calendar)
        let origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: PlannerText.separator)
        toolTip = origin.isEmpty || item.kind == .session ? full : full + "\n" + origin
        setAccessibilityLabel(PlannerText.accessibility(item, now: now, calendar: calendar))
        setAccessibilityRole(item.kind == .block || item.kind == .routine ? .button : .group)
        var actions: [NSAccessibilityCustomAction] = []
        if startable { actions = [NSAccessibilityCustomAction(name: "Empezar") { [weak self] in self?.start(); return true }] }
        if item.kind == .routine {
            actions = [NSAccessibilityCustomAction(name: item.done ? "Marcar como pendiente" : "Marcar como hecha") { [weak self] in self.map { $0.onToggle($0.item.id) }; return true }]
        }
        setAccessibilityCustomActions(actions)
        let size = bounds.size
        let room = min(size.width, placement.uncovered ?? size.width) - 2 * border - 12
        let start = PlannerStartButton.width(room: room), right = min(size.width, placement.uncovered ?? size.width)
        play?.compact = start.compact
        play?.frame = NSRect(x: right - border - 6 - start.width, y: max(border, size.height - border - 6 - 24), width: start.width, height: 24)
        play?.setAccessibilityLabel("Empezar «\(item.title)»")
        refreshPlay()
        if let check {
            // CSS: a 24 px check with margins −4 −2 −4 −4 in the title row.
            let top = placement.short ? (size.height - 24) / 2 : border + 6 - 4
            check.frame = NSRect(x: border + 8 - 4, y: top, width: 24, height: 24)
            check.done = item.done
            check.setAccessibilityLabel((item.done ? "Hecha: " : "Marcar como hecha: ") + item.title)
        }
        needsDisplay = true
    }
    override func accessibilityPerformPress() -> Bool {
        if startable { start(); return true }
        if item.kind == .routine { onToggle(item.id); return true }
        return false
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point); return hit === self ? nil : hit
    }

    var titleFont: NSFont { item.kind == .routine || (item.done && item.kind != .routine) ? PlannerText.quietTitleFont : PlannerText.titleFont }
    var titleColor: NSColor { item.done && item.kind != .routine ? palette.muted : item.kind == .event ? palette.eventText : palette.foreground }
    /// Width available to the text after the routine check and, in a covered cascade, the next lane.
    var textWidth: CGFloat {
        let visible = min(bounds.width, placement.uncovered ?? bounds.width)
        return max(1, visible - 2 * (border + 8))
    }

    override func draw(_ dirtyRect: NSRect) {
        if item.kind == .session { drawUnplanned(); return }
        let radius: CGFloat = item.kind == .routine ? 14 : 8
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: border / 2, dy: border / 2), xRadius: radius - border / 2, yRadius: radius - border / 2)
        box.lineWidth = border
        switch item.kind {
        case .proposal:
            palette.background.setFill(); NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            box.setLineDash([4.5, 3], count: 2, phase: 0); palette.proposal.setStroke()
        case .event, .routine: palette.event.setStroke()
        case .block: (item.active ? palette.active : palette.outline(item.depth)).setStroke()
        case .session: break
        }
        box.stroke()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bounds.insetBy(dx: border, dy: border), xRadius: radius - border, yRadius: radius - border).addClip()
        drawText()
        NSGraphicsContext.restoreGraphicsState()
    }
    private func drawText() {
        let x = border + 8, routine = item.kind == .routine
        let titleX = routine ? x - 4 + 24 - 2 + 6 : x, titleWidth = textWidth - (titleX - x)
        let sub = sub
        if placement.short {
            let top = border + 2, height = bounds.height - 2 * border - 4, middle = top + height / 2
            let subText = sub.explicit ? sub.text : nil
            let subWidth = subText.map { PlannerText.width($0, PlannerText.subFont) } ?? 0
            let room = max(0, titleWidth - (subText == nil ? 0 : subWidth + 6))
            let title = PlannerText.ellipsized(item.title, width: room, font: titleFont)
            PlannerText.draw(title, x: titleX, top: middle - PlannerText.titleLine / 2, height: PlannerText.titleLine, font: titleFont, color: titleColor)
            if let subText {
                let subX = titleX + min(room, PlannerText.width(title, titleFont)) + 6
                PlannerText.draw(subText, x: subX, top: middle - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
            }
            return
        }
        var y = border + 6
        let titleLines = PlannerText.wrap(item.title, width: titleWidth, font: titleFont)
        // A routine's row is as tall as its check (16 px of margin box) and centres the title.
        let rowHeight = max(routine ? 16 : 0, CGFloat(titleLines.count) * PlannerText.titleLine)
        var lineTop = y + (rowHeight - CGFloat(titleLines.count) * PlannerText.titleLine) / 2
        for line in titleLines {
            PlannerText.draw(line, x: titleX, top: lineTop, height: PlannerText.titleLine, font: titleFont, color: titleColor); lineTop += PlannerText.titleLine
        }
        y += rowHeight + 2
        for line in PlannerText.wrap(sub.text, width: textWidth, font: PlannerText.subFont) {
            PlannerText.draw(line, x: x, top: y, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted); y += PlannerText.subLine
        }
    }
    /// «Sin planificar · llamada con Budgy · 25 min» on the shallow fill, cut with «…».
    private func drawUnplanned() {
        palette.fill(item.depth).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        guard bounds.height >= 14 else { return }
        let text = PlannerText.ellipsized(PlannerText.unplanned(item), width: bounds.width - 16, font: PlannerText.labelFont)
        (text as NSString).draw(at: NSPoint(x: 8, y: 4), withAttributes: [.font: PlannerText.labelFont, .foregroundColor: palette.foreground])
    }
}

/// iPhone hatching and the now line, over the boxes; it never takes the mouse.
final class PlannerOverlay: NSView {
    weak var grid: PlannerGrid?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let grid else { return }
        let palette = grid.palette
        for placement in grid.placements { for rect in placement.hatches where rect.intersects(dirtyRect) { Self.hatch(rect, color: palette.hatch, period: 6) } }
        let geometry = grid.geometry, state = grid.state
        if let day = geometry.dayIndex(state.now) {
            let y = geometry.y(state.now, day: day), x = geometry.columnX(day) + 1
            guard y >= geometry.y(hour: Double(geometry.firstHour)), y <= geometry.y(hour: Double(geometry.lastHour)) else { return }
            palette.now.setFill()
            NSRect(x: x, y: y, width: geometry.columnWidth - 1, height: 1.5).fill()
            NSBezierPath(ovalIn: NSRect(x: x - 4, y: y - 4, width: 8, height: 8)).fill()
        }
    }
    /// CSS `repeating-linear-gradient(135deg, colour 0 1.5px, transparent 1.5px period)`, clipped to radius 7.
    static func hatch(_ rect: NSRect, color: NSColor, period: CGFloat, radius: CGFloat = 7) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        let root = sqrt(2.0) / 2, length = rect.width + rect.height
        let stripes = NSBezierPath(); stripes.lineWidth = 1.5
        // Along the gradient axis (down-right) from the top-left corner; each stripe runs up-right.
        var t: CGFloat = 0.75
        while t < length * root + period {
            let center = NSPoint(x: rect.minX + t * root, y: rect.minY + t * root)
            stripes.move(to: NSPoint(x: center.x - length * root, y: center.y + length * root))
            stripes.line(to: NSPoint(x: center.x + length * root, y: center.y - length * root))
            t += period
        }
        color.setStroke(); stripes.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Hour grid with the items of the visible days, what really happened and the drag drafts.
final class PlannerGrid: NSView, NSViewToolTipOwner {
    enum Gesture {
        case create(day: Int, from: Date, to: Date)
        case move(id: String, grab: TimeInterval, start: Date, end: Date)
        case resize(id: String, start: Date, end: Date)
    }
    var state: PlannerState
    var palette: PlannerPalette { didSet { itemViews.values.forEach { $0.palette = palette }; needsDisplay = true; overlay.needsDisplay = true } }
    private(set) var geometry: PlannerGeometry
    private(set) var placements: [PlannerPlacement] = []
    private(set) var itemViews: [String: PlannerItemView] = [:]
    private(set) var gesture: Gesture?
    private(set) var dropTime: Date?
    let overlay = PlannerOverlay()
    private var moved = false
    private(set) var hoveredID: String?
    var onStart: (String) -> Void = { _ in }, onToggleRoutine: (String) -> Void = { _ in }
    var onCreateBlock: (Date, Date) -> Void = { _, _ in }, onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }
    var onDropTask: (String, Date) -> Void = { _, _ in }
    override var isFlipped: Bool { true }

    init(state: PlannerState, palette: PlannerPalette) {
        self.state = state; self.palette = palette; geometry = PlannerGeometry(state: state, width: 0)
        super.init(frame: .zero)
        overlay.grid = self; addSubview(overlay)
        registerForDraggedTypes([PlannerPasteboard.task])
        setAccessibilityRole(.group); setAccessibilityLabel("Calendario")
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ state: PlannerState) { self.state = state; gesture = nil; relayout() }
    func relayout() {
        geometry = PlannerGeometry(state: state, width: bounds.width)
        var items = state.items
        if case let .move(id, _, start, end)? = gesture, let index = items.firstIndex(where: { $0.id == id }) { items[index].start = start; items[index].end = end }
        if case let .resize(id, start, end)? = gesture, let index = items.firstIndex(where: { $0.id == id }) { items[index].start = start; items[index].end = end }
        placements = geometry.placements(items, mode: state.mode)
        var reused: [String: PlannerItemView] = [:]
        for placement in placements {
            let view: PlannerItemView
            if let existing = itemViews[placement.item.id], existing.item.kind == placement.item.kind {
                existing.now = state.now; existing.calendar = state.calendar; existing.placement = placement; view = existing
            } else {
                view = PlannerItemView(placement, palette: palette, now: state.now, calendar: state.calendar)
                view.onStart = { [weak self] in self?.onStart($0) }
                view.onToggle = { [weak self] in self?.onToggleRoutine($0) }
            }
            view.hovered = placement.item.id == hoveredID
            reused[placement.item.id] = view
            // Placement order is drawing order: sessions under the boxes, later lanes on top; all under the overlay.
            addSubview(view, positioned: .below, relativeTo: overlay)
        }
        for (id, view) in itemViews where reused[id] !== view { view.removeFromSuperview() }
        itemViews = reused
        overlay.frame = bounds
        removeAllToolTips()
        for placement in placements { addToolTip(placement.frame, owner: self, userData: nil) }
        needsDisplay = true; overlay.needsDisplay = true
    }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size; super.setFrameSize(newSize); if changed { relayout() }
    }
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        placement(at: point).flatMap { itemViews[$0.item.id]?.toolTip } ?? ""
    }
    func placement(at point: NSPoint) -> PlannerPlacement? { placements.last { $0.frame.contains(point) } }

    // MARK: hover ▶
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    func hover(at point: NSPoint?) {
        hover(id: point.flatMap { placement(at: $0) }.flatMap { $0.item.kind == .block ? $0.item.id : nil })
    }
    func hover(id: String?) {
        guard id != hoveredID else { return }
        hoveredID = id; for (key, view) in itemViews { view.hovered = key == id }
        needsDisplay = true
    }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover(at: nil) }

    // MARK: create, move, resize
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil); moved = false
        guard let slot = geometry.time(at: point) else { return }
        if let hit = placement(at: point) {
            let item = hit.item
            guard item.editable, [.block, .event, .routine].contains(item.kind) else { gesture = nil; return }
            if point.y >= hit.frame.maxY - 6 && point.y <= hit.frame.maxY + 2 { gesture = .resize(id: item.id, start: item.start, end: item.end) }
            else { gesture = .move(id: item.id, grab: geometry.snap(day: hit.day, y: point.y).timeIntervalSince(item.start), start: item.start, end: item.end) }
            return
        }
        if event.clickCount == 2 {
            gesture = nil
            let start = geometry.snap(day: slot.day, y: point.y, rule: .down)
            onCreateBlock(start, min(geometry.dayEnd(slot.day), start.addingTimeInterval(3600)))
            return
        }
        gesture = .create(day: slot.day, from: slot.date, to: slot.date)
    }
    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil); moved = true
        switch gesture {
        case let .create(day, from, _)?:
            gesture = .create(day: day, from: from, to: geometry.snap(day: day, y: point.y)); needsDisplay = true
        case let .move(id, grab, start, end)?:
            guard let slot = geometry.time(at: point) else { return }
            let duration = end.timeIntervalSince(start)
            var newStart = slot.date.addingTimeInterval(-grab)
            newStart = max(geometry.days[slot.day], min(newStart, geometry.dayEnd(slot.day).addingTimeInterval(-duration)))
            gesture = .move(id: id, grab: grab, start: newStart, end: newStart.addingTimeInterval(duration)); relayout()
        case let .resize(id, start, _)?:
            guard let day = geometry.dayIndex(start) else { return }
            let minimum = start.addingTimeInterval(TimeInterval(PlannerGeometry.snapMinutes * 60))
            gesture = .resize(id: id, start: start, end: min(geometry.dayEnd(day), max(minimum, geometry.snap(day: day, y: point.y)))); relayout()
        case nil: break
        }
    }
    override func mouseUp(with event: NSEvent) {
        let finished = gesture; gesture = nil
        defer { relayout() }
        guard moved, let finished else { return }
        switch finished {
        case let .create(_, from, to):
            let start = min(from, to), end = max(from, to)
            if end.timeIntervalSince(start) >= TimeInterval(PlannerGeometry.snapMinutes * 60) { onCreateBlock(start, end) }
        case let .move(id, _, start, end), let .resize(id, start, end):
            guard let index = state.items.firstIndex(where: { $0.id == id }), state.items[index].start != start || state.items[index].end != end else { return }
            // The view shows the change at once; the caller confirms or replaces it with the next state.
            state.items[index].start = start; state.items[index].end = end
            onChangeBlock(id, start, end)
        }
    }

    // MARK: drop a task
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard PlannerPasteboard.taskID(from: sender.draggingPasteboard) != nil else { return [] }
        dropTime = geometry.time(at: convert(sender.draggingLocation, from: nil))?.date; needsDisplay = true
        return dropTime == nil ? [] : .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropTime = nil; needsDisplay = true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptDrop(sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil))
    }
    func showDrop(at point: NSPoint) { dropTime = geometry.time(at: point)?.date; needsDisplay = true }
    @discardableResult func acceptDrop(_ pasteboard: NSPasteboard, at point: NSPoint) -> Bool {
        dropTime = nil; needsDisplay = true
        guard let id = PlannerPasteboard.taskID(from: pasteboard), let slot = geometry.time(at: point) else { return false }
        onDropTask(id, slot.date); return true
    }

    // MARK: drawing
    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill(); bounds.fill()
        let top = geometry.y(hour: Double(geometry.firstHour)), bottom = geometry.y(hour: Double(geometry.lastHour))
        let today = state.calendar.startOfDay(for: state.now)
        for (index, day) in geometry.days.enumerated() {
            let x = geometry.columnX(index), width = geometry.columnWidth
            if day == today { palette.today.setFill(); NSRect(x: x + 1, y: top, width: width - 1, height: bottom - top).fill() }
            palette.line.setFill()
            for hour in geometry.firstHour...geometry.lastHour { NSRect(x: x + 1, y: geometry.y(hour: Double(hour)), width: width - 1, height: 1).fill() }
            palette.separator.setFill(); NSRect(x: x, y: top, width: 1, height: bottom - top).fill()
        }
        let labels: [NSAttributedString.Key: Any] = [.font: PlannerText.labelFont, .foregroundColor: palette.muted]
        // The 24:00 line has no label.
        for hour in geometry.firstHour..<geometry.lastHour {
            let text = "\(hour):00" as NSString, width = text.size(withAttributes: labels).width
            text.draw(at: NSPoint(x: PlannerGeometry.gutter - 8 - width, y: geometry.y(hour: Double(hour)) - 7), withAttributes: labels)
        }
        // Shadows outside the hovered and the active boxes (CSS box-shadow never paints under its box).
        for placement in placements where placement.item.kind != .session && (placement.item.active || placement.item.id == hoveredID) {
            let hovered = placement.item.id == hoveredID, radius: CGFloat = placement.item.kind == .routine ? 14 : 8
            NSGraphicsContext.saveGraphicsState()
            let outside = NSBezierPath(rect: bounds); outside.append(NSBezierPath(roundedRect: placement.frame, xRadius: radius, yRadius: radius))
            outside.windingRule = .evenOdd; outside.addClip()
            let shadow = NSShadow(); shadow.shadowOffset = NSSize(width: 0, height: -2); shadow.shadowBlurRadius = hovered ? 8 : 6
            shadow.shadowColor = hovered ? palette.shadow.withAlphaComponent(0.08) : palette.activeShadow.withAlphaComponent(0.16); shadow.set()
            palette.background.setFill(); NSBezierPath(roundedRect: placement.frame, xRadius: radius, yRadius: radius).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        // What really happened, under the boxes.
        for placement in placements {
            let color = placement.item.kind == .routine ? palette.routineDone : palette.fill(placement.item.depth)
            for rect in placement.fills where rect.intersects(dirtyRect) { color.setFill(); NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill() }
        }
        if case let .create(day, from, to)? = gesture { drawDraft(day: day, start: min(from, to), end: max(from, to)) }
        if let dropTime, let day = geometry.dayIndex(dropTime) { drawDraft(day: day, start: dropTime, end: dropTime.addingTimeInterval(1800)) }
    }
    private func drawDraft(day: Int, start: Date, end: Date) {
        let rect = geometry.box(start, end, day: day, x: geometry.columnX(day) + 5, width: geometry.columnWidth - 9, minimum: PlannerGeometry.minimumHeight)
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: 7.25, yRadius: 7.25); path.lineWidth = 1.5
        palette.hover.setFill(); path.fill(); path.setLineDash([4.5, 3], count: 2, phase: 0); palette.proposal.setStroke(); path.stroke()
        let text = PlannerText.clock(start, state.calendar) + " – " + PlannerText.clock(end, state.calendar)
        (text as NSString).draw(at: NSPoint(x: rect.minX + 9, y: rect.minY + 4), withAttributes: [.font: PlannerText.subFont, .foregroundColor: palette.foreground])
    }
}
