import AppKit

/// ▶ (start) or the round routine check. Hit area stays ≥ 24 px.
final class PlannerIconButton: NSButton {
    enum Glyph { case play, check }
    let glyph: Glyph
    var done = false { didSet { needsDisplay = true } }
    var palette = PlannerPalette(dark: false) { didSet { needsDisplay = true } }
    var handler: (NSEvent.ModifierFlags) -> Void = { _ in }
    override var acceptsFirstResponder: Bool { false }
    init(_ glyph: Glyph) {
        self.glyph = glyph
        super.init(frame: .zero)
        isBordered = false; title = ""; target = self; action = #selector(invoke); focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler(NSApp.currentEvent?.modifierFlags ?? []) }
    override func draw(_ dirtyRect: NSRect) {
        let side = min(bounds.width, bounds.height), circle = NSRect(x: (bounds.width - side) / 2 + 1, y: (bounds.height - side) / 2 + 1, width: side - 2, height: side - 2)
        let ring = NSBezierPath(ovalIn: circle)
        switch glyph {
        case .play:
            palette.foreground.setFill(); ring.fill()
            let c = NSPoint(x: circle.midX + 1, y: circle.midY), r = side * 0.2
            let triangle = NSBezierPath(); triangle.move(to: NSPoint(x: c.x - r * 0.8, y: c.y - r)); triangle.line(to: NSPoint(x: c.x + r, y: c.y))
            triangle.line(to: NSPoint(x: c.x - r * 0.8, y: c.y + r)); triangle.close(); palette.background.setFill(); triangle.fill()
        case .check:
            let inner = NSBezierPath(ovalIn: circle.insetBy(dx: 3, dy: 3)); inner.lineWidth = 1.5
            if done { palette.foreground.setFill(); inner.fill() } else { palette.background.setFill(); inner.fill(); palette.routine.setStroke(); inner.stroke() }
            if done {
                let r = circle.insetBy(dx: 3, dy: 3), mark = NSBezierPath()
                mark.move(to: NSPoint(x: r.minX + r.width * 0.28, y: r.midY)); mark.line(to: NSPoint(x: r.minX + r.width * 0.45, y: r.minY + r.height * 0.68))
                mark.line(to: NSPoint(x: r.minX + r.width * 0.74, y: r.minY + r.height * 0.32))
                mark.lineWidth = 1.8; mark.lineCapStyle = .round; mark.lineJoinStyle = .round; palette.background.setStroke(); mark.stroke()
            }
        }
    }
}

/// One drawn item. The body lets mouse events through to the grid (move, resize); only its buttons take clicks.
final class PlannerItemView: NSView {
    var placement: PlannerPlacement { didSet { refresh() } }
    var palette: PlannerPalette { didSet { play?.palette = palette; check?.palette = palette; needsDisplay = true } }
    var now: Date, calendar: Calendar
    var hovered = false { didSet { if hovered != oldValue { play?.isHidden = !hovered } } }
    let play: PlannerIconButton?, check: PlannerIconButton?
    var onStart: (String) -> Void = { _ in }, onOpenSession: (String) -> Void = { _ in }, onToggle: (String) -> Void = { _ in }
    override var isFlipped: Bool { true }
    var item: PlannerItem { placement.item }
    var label: PlannerLabel { PlannerText.label(item, now: now) }

    init(_ placement: PlannerPlacement, palette: PlannerPalette, now: Date, calendar: Calendar) {
        self.placement = placement; self.palette = palette; self.now = now; self.calendar = calendar
        play = placement.item.kind == .block ? PlannerIconButton(.play) : nil
        check = placement.item.kind == .routine ? PlannerIconButton(.check) : nil
        super.init(frame: placement.frame)
        clipsToBounds = true
        for button in [play, check].compactMap({ $0 }) { button.palette = palette; addSubview(button) }
        play?.isHidden = true
        play?.handler = { [weak self] flags in self?.start(option: flags.contains(.option)) }
        check?.handler = { [weak self] _ in self.map { $0.onToggle($0.item.id) } }
        setAccessibilityElement(true)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func start(option: Bool) { option ? onOpenSession(item.id) : onStart(item.id) }

    func refresh() {
        frame = placement.frame
        let full = PlannerText.full(label), origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: PlannerText.separator)
        toolTip = origin.isEmpty ? full : full + "\n" + origin
        setAccessibilityLabel(PlannerText.accessibility(item, now: now, calendar: calendar))
        setAccessibilityRole(item.kind == .block || item.kind == .routine ? .button : .group)
        var actions: [NSAccessibilityCustomAction] = []
        if item.kind == .block {
            actions = [NSAccessibilityCustomAction(name: "Empezar") { [weak self] in self?.start(option: false); return true },
                       NSAccessibilityCustomAction(name: "Abrir panel de sesión") { [weak self] in self?.start(option: true); return true }]
        }
        if item.kind == .routine {
            actions = [NSAccessibilityCustomAction(name: item.done ? "Marcar como pendiente" : "Marcar como hecha") { [weak self] in self.map { $0.onToggle($0.item.id) }; return true }]
        }
        setAccessibilityCustomActions(actions)
        let side: CGFloat = placement.outline.height >= 32 && placement.outline.width >= 60 ? 28 : 24
        // Covered by a later lane: ▶ sits at the end of the strip left uncovered, never under the other block.
        let visibleEnd = min(placement.outline.maxX, placement.uncovered ?? placement.outline.maxX)
        play?.frame = NSRect(x: max(0, visibleEnd - side - 2), y: placement.outline.minY + 2, width: side, height: min(side, max(24, placement.outline.height - 2)))
        play?.setAccessibilityLabel("Empezar «\(item.title)»")
        check?.frame = NSRect(x: 2, y: placement.outline.minY + max(0, min(4, (placement.outline.height - 24) / 2)), width: 24, height: 24)
        check?.done = item.done
        check?.setAccessibilityLabel((item.done ? "Hecha: " : "Marcar como hecha: ") + item.title)
        needsDisplay = true
    }
    override func accessibilityPerformPress() -> Bool {
        if item.kind == .block { start(option: false); return true }
        if item.kind == .routine { onToggle(item.id); return true }
        return false
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point); return hit === self ? nil : hit
    }

    /// Frame where the label goes (inside the outline; past the check of a routine).
    /// From the top of the outline to the bottom of the drawn extent: an overrun also gives room to the label.
    var textRect: NSRect {
        let o = placement.outline, covered = placement.uncovered.map { $0 < o.width } ?? false
        // A covered strip ends at the next lane's outline, which already separates the label.
        let pad: CGFloat = covered ? 2 : o.width < 100 ? 3 : 6, leading: CGFloat = item.kind == .routine ? 30 : pad
        // Wide blocks keep room for ▶ so hovering never reflows the label; narrow ones let ▶ cover it.
        let trailing: CGFloat = pad + (play.map { o.width >= 110 ? $0.frame.width : 0 } ?? 0)
        let height = bounds.height - o.minY, visible = min(o.width, placement.uncovered ?? o.width)
        return NSRect(x: o.minX + leading, y: o.minY + (height < 28 ? (height - PlannerText.lineHeight) / 2 - 1 : 4), width: max(1, visible - leading - (covered ? 1 : trailing)), height: max(PlannerText.lineHeight, height - 4))
    }
    var lines: PlannerLines { PlannerText.lines(label, width: textRect.width, height: textRect.height + 4) }

    override func draw(_ dirtyRect: NSRect) {
        let o = placement.outline.insetBy(dx: 0.75, dy: 0.75), radius: CGFloat = 6
        let outline = NSBezierPath(roundedRect: o, xRadius: radius, yRadius: radius); outline.lineWidth = 1.5
        switch item.kind {
        case .block:
            palette.background.setFill(); outline.fill()
            if let fill = placement.fill { palette.fill(item.depth).setFill(); NSBezierPath(roundedRect: fill.insetBy(dx: 0.75, dy: 0), xRadius: radius, yRadius: radius).fill() }
            drawHatches(); palette.outline(item.depth).setStroke(); outline.stroke()
        case .session:
            palette.background.setFill(); outline.fill(); palette.fill(item.depth).setFill(); outline.fill(); drawHatches()
        case .event:
            palette.background.setFill(); outline.fill(); palette.event.setStroke(); outline.stroke()
        case .routine:
            (item.done ? palette.routineDone : palette.background).setFill(); outline.fill(); palette.routine.setStroke(); outline.stroke()
        case .proposal:
            palette.background.setFill(); outline.fill(); outline.setLineDash([5, 3], count: 2, phase: 0)
            palette.outline(item.depth).setStroke(); outline.stroke()
        }
        drawText()
    }
    private func drawHatches() {
        for rect in placement.hatches {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 0), xRadius: 4, yRadius: 4).addClip()
            let stripes = NSBezierPath(); stripes.lineWidth = 1.5
            var x = rect.minX - rect.height
            while x < rect.maxX { stripes.move(to: NSPoint(x: x, y: rect.maxY)); stripes.line(to: NSPoint(x: x + rect.height, y: rect.minY)); x += 6 }
            palette.hatch.setStroke(); stripes.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    private func drawText() {
        let rect = textRect, lines = lines
        let title: [NSAttributedString.Key: Any] = [.font: PlannerText.titleFont, .foregroundColor: palette.foreground]
        let figure: [NSAttributedString.Key: Any] = [.font: PlannerText.figureFont, .foregroundColor: palette.foreground]
        let secondary: [NSAttributedString.Key: Any] = [.font: PlannerText.figureFont, .foregroundColor: palette.muted]
        // Runs of one line, left to right; over iPhone hatching each run gets a backing so it stays legible.
        var rows: [[(String, [NSAttributedString.Key: Any])]] = []
        if lines.inline {
            var row: [(String, [NSAttributedString.Key: Any])] = []
            if !lines.title.isEmpty { row.append((lines.title, title)) }
            if let value = lines.figure.first { row.append(((lines.title.isEmpty ? "" : PlannerText.separator) + value, figure)) }
            if let value = lines.secondary { row.append((PlannerText.separator + value, secondary)) }
            rows = [row]
        } else {
            if let lead = lines.lead { rows.append([(lead, title)]) }
            if !lines.title.isEmpty { rows.append([(lines.title, title)]) }
            rows += lines.figure.map { [($0, figure)] }
            if let value = lines.secondary, let shortened = PlannerText.shorten(value, width: rect.width, font: PlannerText.figureFont) { rows.append([(shortened, secondary)]) }
        }
        var y = rect.minY
        for row in rows {
            let width = row.reduce(0) { $0 + PlannerText.width($1.0, $1.1[.font] as! NSFont) }
            let line = NSRect(x: rect.minX - 2, y: y - 1, width: min(width, rect.width) + 4, height: PlannerText.lineHeight + 1)
            if placement.hatches.contains(where: { $0.intersects(line) }) {
                palette.background.withAlphaComponent(0.9).setFill(); NSBezierPath(roundedRect: line, xRadius: 3, yRadius: 3).fill()
            }
            var x = rect.minX
            for (text, attributes) in row { (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attributes); x += PlannerText.width(text, attributes[.font] as! NSFont) }
            y += PlannerText.lineHeight
        }
    }
}

/// Hour grid with the items of the visible days, the now line and the drag drafts.
final class PlannerGrid: NSView, NSViewToolTipOwner {
    enum Gesture {
        case create(day: Int, from: Date, to: Date)
        case move(id: String, grab: TimeInterval, start: Date, end: Date)
        case resize(id: String, start: Date, end: Date)
    }
    var state: PlannerState
    var palette: PlannerPalette { didSet { itemViews.values.forEach { $0.palette = palette }; needsDisplay = true } }
    private(set) var geometry: PlannerGeometry
    private(set) var placements: [PlannerPlacement] = []
    private(set) var itemViews: [String: PlannerItemView] = [:]
    private(set) var gesture: Gesture?
    private(set) var dropTime: Date?
    private var moved = false, hoveredID: String?
    var onStart: (String) -> Void = { _ in }, onOpenSession: (String) -> Void = { _ in }, onToggleRoutine: (String) -> Void = { _ in }
    var onCreateBlock: (Date, Date) -> Void = { _, _ in }, onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }
    var onDropTask: (String, Date) -> Void = { _, _ in }
    override var isFlipped: Bool { true }

    init(state: PlannerState, palette: PlannerPalette) {
        self.state = state; self.palette = palette; geometry = PlannerGeometry(state: state, width: 0)
        super.init(frame: .zero)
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
                view = PlannerItemView(placement, palette: palette, now: state.now, calendar: state.calendar); addSubview(view)
                view.onStart = { [weak self] in self?.onStart($0) }; view.onOpenSession = { [weak self] in self?.onOpenSession($0) }
                view.onToggle = { [weak self] in self?.onToggleRoutine($0) }
            }
            view.hovered = placement.item.id == hoveredID
            reused[placement.item.id] = view
            if placement.cascaded { addSubview(view, positioned: .above, relativeTo: nil) }
        }
        for (id, view) in itemViews where reused[id] !== view { view.removeFromSuperview() }
        itemViews = reused
        removeAllToolTips()
        for placement in placements { addToolTip(placement.frame, owner: self, userData: nil) }
        needsDisplay = true
    }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width; super.setFrameSize(newSize); if changed { relayout() }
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
        let id = point.flatMap { placement(at: $0) }.flatMap { $0.item.kind == .block ? $0.item.id : nil }
        hoveredID = id; for (key, view) in itemViews { view.hovered = key == id }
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
            let outlineBottom = hit.frame.minY + hit.outline.maxY
            if point.y >= outlineBottom - 6 && point.y <= outlineBottom + 2 { gesture = .resize(id: item.id, start: item.start, end: item.end) }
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
        let hour = PlannerGeometry.hourHeight, gutter = PlannerGeometry.gutter
        let labels: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: palette.muted]
        palette.line.setFill()
        for index in 0...24 { NSRect(x: gutter, y: CGFloat(index) * hour, width: bounds.width - gutter, height: 1).fill() }
        for day in 0...geometry.days.count { NSRect(x: geometry.columnX(day) - (day == geometry.days.count ? 1 : 0), y: 0, width: 1, height: bounds.height).fill() }
        for index in 1..<24 { ("\(index):00" as NSString).draw(at: NSPoint(x: 8, y: CGFloat(index) * hour - 7), withAttributes: labels) }
        if case let .create(day, from, to)? = gesture { drawDraft(day: day, start: min(from, to), end: max(from, to)) }
        if let dropTime, let day = geometry.dayIndex(dropTime) { drawDraft(day: day, start: dropTime, end: dropTime.addingTimeInterval(1800)) }
        if let day = geometry.dayIndex(state.now) {
            let y = geometry.y(state.now, day: day), x = geometry.columnX(day)
            palette.now.setFill(); NSRect(x: x, y: y - 0.75, width: geometry.columnWidth, height: 1.5).fill()
            NSBezierPath(ovalIn: NSRect(x: x - 4, y: y - 4, width: 8, height: 8)).fill()
        }
    }
    private func drawDraft(day: Int, start: Date, end: Date) {
        let top = geometry.y(start, day: day), rect = NSRect(x: geometry.columnX(day) + 2, y: top, width: geometry.columnWidth - 4, height: max(PlannerGeometry.minimumHeight, geometry.y(end, day: day) - top))
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: 6, yRadius: 6); path.lineWidth = 1.5
        palette.hover.setFill(); path.fill(); path.setLineDash([5, 3], count: 2, phase: 0); palette.foreground.setStroke(); path.stroke()
        let text = PlannerText.clock(start, state.calendar) + "–" + PlannerText.clock(end, state.calendar)
        (text as NSString).draw(at: NSPoint(x: rect.minX + 6, y: rect.minY + 4), withAttributes: [.font: PlannerText.figureFont, .foregroundColor: palette.foreground])
    }
}
