import AppKit

/// The round routine check: a 24 px hit area around a 16 px circle (filled with ✓ when done).
final class PlannerIconButton: NSButton {
    var done = false { didSet { needsDisplay = true } }
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var handler: () -> Void = {}
    override var acceptsFirstResponder: Bool { false }
    private(set) var feedback: ControlFeedback!
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; target = self; action = #selector(invoke); focusRingType = .none
        feedback = ControlFeedback(self)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
        if done {
            palette.foreground.setFill(); NSBezierPath(ovalIn: circle).fill(); feedback.fill(NSBezierPath(ovalIn: circle), .primary)
            let font = NSFont.systemFont(ofSize: 9), mark = "✓" as NSString
            let size = mark.size(withAttributes: [.font: font])
            mark.draw(at: NSPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2), withAttributes: [.font: font, .foregroundColor: palette.onForeground])
        } else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.5
            feedback.fill(ring)
            feedback.blend(palette.check, palette.foreground).setStroke(); ring.stroke()
        }
    }
}

/// The block's one control, pinned to its top-right padding: a 20 px round ▶ («Empezar bloque», accent on a quiet
/// accent disc) and, while the block's session runs, a ■ in the same spot («Terminar bloque»), so a block starts and
/// ends from the same place. Once finished the spot keeps a quiet ✓ (no disc: un bloque = una sesión, never a second
/// ▶); while its hours last, hovering it shows ↻ «Reanudar bloque», which reopens that same session. A press that
/// drags (4 px or more) is handed to the grid, which moves the block; a click without drag runs it.
final class PlannerStartButton: NSButton {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    enum Mode { case start, finish, finished, resume }
    var mode = Mode.start { didSet { if mode != oldValue { needsDisplay = true; refreshLabels() } } }
    /// The block's session runs: ■ finishes it.
    var running: Bool { mode == .finish }
    /// Not hovered: only the quiet disc is drawn (no ring) and only the disc takes the click, so the rest of the box
    /// can still be grabbed to move it.
    var resting = false { didSet { if resting != oldValue { needsDisplay = true } } }
    var handler: () -> Void = {}
    static let startLabel = "Empezar bloque", finishLabel = "Terminar bloque", finishedLabel = "Bloque terminado", resumeLabel = "Reanudar bloque"
    /// The drawn disc, the square hit area around it, and the travel that turns a press into a move.
    static let disc: CGFloat = 20, hit: CGFloat = 24, dragThreshold: CGFloat = 4
    override var acceptsFirstResponder: Bool { false }
    private(set) var feedback: ControlFeedback!
    /// The press while it may still become a drag; `handedOff` once the grid owns the gesture.
    private var down: NSEvent?
    private(set) var handedOff = false
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; target = self; action = #selector(invoke); focusRingType = .none
        feedback = ControlFeedback(self)
        refreshLabels()
    }
    required init?(coder: NSCoder) { fatalError() }
    var label: String {
        switch mode { case .start: Self.startLabel; case .finish: Self.finishLabel; case .finished: Self.finishedLabel; case .resume: Self.resumeLabel }
    }
    func refreshLabels() { toolTip = label; setAccessibilityLabel(toolTip) }
    @objc func invoke() { handler() }
    // No NSButton tracking loop (it would swallow the drag): the press is followed here.
    override func mouseDown(with event: NSEvent) { down = event; handedOff = false; feedback.press(true) }
    override func mouseDragged(with event: NSEvent) {
        guard let down else { return }
        if !handedOff {
            let dx = event.locationInWindow.x - down.locationInWindow.x, dy = event.locationInWindow.y - down.locationInWindow.y
            guard hypot(dx, dy) >= Self.dragThreshold else { return }
            handedOff = true; feedback.press(false)
            nextResponder?.mouseDown(with: down)
        }
        nextResponder?.mouseDragged(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        feedback.press(false)
        let pressed = down != nil, handed = handedOff
        down = nil; handedOff = false
        if handed { nextResponder?.mouseUp(with: event); return }
        if pressed, bounds.contains(convert(event.locationInWindow, from: nil)) { invoke() }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        // A finished block's ✓ is only a mark: a press on it is the grid's (select, move).
        if mode == .finished { return nil }
        guard resting, !isHidden, let superview else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        return discRect.insetBy(dx: -2, dy: -2).contains(local) ? self : nil
    }
    /// The disc's size: 20 px, smaller in a box too short for it (a 15-min block), so it never crosses the outline.
    var discSize = PlannerStartButton.disc { didSet { if discSize != oldValue { needsDisplay = true } } }
    /// The disc, centred in the hit area.
    var discRect: NSRect { NSRect(x: (bounds.width - discSize) / 2, y: (bounds.height - discSize) / 2, width: discSize, height: discSize) }
    override func draw(_ dirtyRect: NSRect) {
        let disc = discRect, k = discSize / Self.disc
        if mode == .finished {
            // ✓: a quiet 1.5 px tick in the muted text colour, no disc.
            let tick = NSBezierPath(); tick.lineWidth = 1.5; tick.lineCapStyle = .round; tick.lineJoinStyle = .round
            tick.move(to: NSPoint(x: disc.midX - 4 * k, y: disc.midY)); tick.line(to: NSPoint(x: disc.midX - 1.2 * k, y: disc.midY + 3 * k))
            tick.line(to: NSPoint(x: disc.midX + 4.2 * k, y: disc.midY - 3.4 * k))
            palette.muted.setStroke(); tick.stroke(); return
        }
        let shape = NSBezierPath(ovalIn: disc)
        palette.startFill.setFill(); shape.fill(); feedback.fill(shape)
        if !resting { palette.startRing.setStroke(); shape.lineWidth = 1; shape.stroke() }
        palette.startGlyph.setFill()
        if mode == .resume {
            // ↻: a circle open at the top right, its arrowhead at the end pointing on clockwise (the view is flipped:
            // angles grow clockwise on screen).
            let radius = 4.2 * k, center = NSPoint(x: disc.midX, y: disc.midY), end = 290 * CGFloat.pi / 180
            let arc = NSBezierPath(); arc.lineWidth = 1.5; arc.lineCapStyle = .round
            arc.appendArc(withCenter: center, radius: radius, startAngle: 20, endAngle: 280, clockwise: false)
            palette.startGlyph.setStroke(); arc.stroke()
            let tip = NSPoint(x: center.x + radius * cos(end), y: center.y + radius * sin(end))
            let d = NSPoint(x: -sin(end), y: cos(end)), n = NSPoint(x: -d.y, y: d.x), head = NSBezierPath()
            head.move(to: NSPoint(x: tip.x + d.x * 2.6 * k, y: tip.y + d.y * 2.6 * k))
            head.line(to: NSPoint(x: tip.x + n.x * 2.4 * k - d.x * 0.6 * k, y: tip.y + n.y * 2.4 * k - d.y * 0.6 * k))
            head.line(to: NSPoint(x: tip.x - n.x * 2.4 * k - d.x * 0.6 * k, y: tip.y - n.y * 2.4 * k - d.y * 0.6 * k))
            head.close(); head.fill()
            return
        }
        if running {
            // ■: a 7 px rounded square, centred.
            NSBezierPath(roundedRect: NSRect(x: disc.midX - 3.5 * k, y: disc.midY - 3.5 * k, width: 7 * k, height: 7 * k), xRadius: 1.2 * k, yRadius: 1.2 * k).fill()
            return
        }
        // The ▶ as a path, optically centred (a hair right of the middle).
        let glyph = NSBezierPath(), cx = disc.midX + 0.75, cy = disc.midY
        glyph.move(to: NSPoint(x: cx - 3 * k, y: cy - 4 * k)); glyph.line(to: NSPoint(x: cx + 4 * k, y: cy)); glyph.line(to: NSPoint(x: cx - 3 * k, y: cy + 4 * k)); glyph.close()
        glyph.fill()
    }
}

/// One planned box (or an unplanned session's fill). The body lets mouse events through to the grid (move,
/// resize); only its buttons take clicks.
final class PlannerItemView: NSView {
    var placement: PlannerPlacement { didSet { refresh() } }
    var palette: PlannerPalette { didSet { play?.palette = palette; check?.palette = palette; needsDisplay = true } }
    var now: Date, calendar: Calendar
    var hovered = false { didSet { if hovered != oldValue { refreshPlay(); needsDisplay = true } } }
    /// Selected (BloqueGestos 2): 1.5 border in its colour.
    var related = false { didSet { if oldValue != related { needsDisplay = true } } }
    var selected = false { didSet { if selected != oldValue { refreshPlay(); needsDisplay = true } } }
    /// The next block of today that can start (diseño B): its ▶ shows at rest; the others only on hover or selection.
    var next = false { didSet { if next != oldValue { refreshPlay() } } }
    /// The resize grip at the bottom edge: on a block selected by a click and while it is being moved or resized;
    /// gone once the pointer lets go of a drag (the block stays selected).
    var grip = false { didSet { if grip != oldValue { needsDisplay = true } } }
    /// The grip is drawn only where the bottom edge resizes: an own block, tall enough, and not finished (its worked
    /// part never resizes, so a finished block shows no handle; the grid gives it no resize cursor either).
    var showsGrip: Bool {
        grip && item.editable && item.kind == .block && !(item.finished && !item.active) && bounds.height >= 24
    }
    let play: PlannerStartButton?, check: PlannerIconButton?
    var onStart: (String) -> Void = { _ in }, onToggle: (String) -> Void = { _ in }, onFinish: (String) -> Void = { _ in }
    var onResume: (String) -> Void = { _ in }
    /// The primary action (VoiceOver's press, as a click): opens the block's or event's card. Starting, finishing and
    /// resuming stay explicit (▶ ■ ↻, the custom actions and the menu items).
    var onOpen: (String) -> Void = { _ in }
    override var isFlipped: Bool { true }
    var item: PlannerItem { placement.item }
    var startable: Bool { item.kind == .block && !item.done && !item.active && !item.finished }
    /// The block's own session runs: its control is ■.
    var finishable: Bool { item.kind == .block && item.active }
    /// Its session was finished: ✓ in the control's spot, never ▶.
    var finishedBlock: Bool { item.kind == .block && item.finished && !item.active }
    /// A finished block whose session can go on: ↻ «Reanudar bloque» on hover, in its menu and its actions.
    var resumable: Bool { finishedBlock && item.resumable }

    init(_ placement: PlannerPlacement, palette: PlannerPalette, now: Date, calendar: Calendar) {
        self.placement = placement; self.palette = palette; self.now = now; self.calendar = calendar
        play = placement.item.kind == .block ? PlannerStartButton() : nil
        check = placement.item.kind == .routine ? PlannerIconButton() : nil
        super.init(frame: placement.frame)
        for button in [play, check].compactMap({ $0 }) as [NSButton] { addSubview(button) }
        play?.palette = palette; check?.palette = palette
        play?.isHidden = true
        play?.handler = { [weak self] in
            guard let self else { return }
            if self.finishable { self.finish() } else if self.resumable { self.resume() } else if self.startable { self.start() }
        }
        check?.handler = { [weak self] in self.map { $0.onToggle($0.item.id) } }
        setAccessibilityElement(true)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func start() { onStart(item.id) }
    func finish() { onFinish(item.id) }
    func resume() { onResume(item.id) }
    /// ▶ shows on hover, and at rest on a block of today that has not ended (a 15-min box with no hover must still say
    /// it can be started); ■ always shows while the block runs. It always sits in the room the title leaves for it.
    func refreshPlay() {
        // While a task is typed into the block its draft row owns the box: no control over it.
        play?.isHidden = !(finishable || finishedBlock || (startable && (hovered || restsVisible))) || draft != nil
        play?.resting = !hovered
        play?.mode = finishable ? .finish : finishedBlock ? (resumable && hovered ? .resume : .finished) : .start
    }
    var restsVisible: Bool { item.kind == .block && calendar.isDate(item.start, inSameDayAs: now) && item.end > now && (next || selected) }

    private var highContrast = false
    var border: CGFloat { item.active ? 2 : (selected || highContrast ? 1.5 : 1) }
    var sub: (text: String, explicit: Bool) { PlannerText.sub(item, now: now, calendar: calendar) }

    func refresh() {
        highContrast = Theme.systemIncreasesContrast
        frame = placement.frame
        alphaValue = item.dimmed ? 0.35 : 1
        let full = PlannerText.full(item, now: now, calendar: calendar)
        let origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: PlannerText.separator)
        // Each task with the share of this block it was given («25 de 60 min de atención en este bloque»), which is not
        // the task's whole estimate in the column.
        toolTip = ([full, item.syncLabel, origin.isEmpty || item.kind == .session ? nil : origin, PlannerText.pauses(item, calendar), PlannerText.breakdown(item)]
                   + item.parts.map(PlannerBands.help))
            .compactMap { $0 }.joined(separator: "\n")
        setAccessibilityLabel(PlannerText.accessibility(item, now: now, calendar: calendar))
        setAccessibilityRole(item.kind == .block || item.kind == .routine ? .button : .group)
        var actions: [NSAccessibilityCustomAction] = []
        if startable { actions = [NSAccessibilityCustomAction(name: PlannerStartButton.startLabel) { [weak self] in self?.start(); return true }] }
        if finishable { actions = [NSAccessibilityCustomAction(name: PlannerStartButton.finishLabel) { [weak self] in self?.finish(); return true }] }
        if resumable { actions = [NSAccessibilityCustomAction(name: PlannerStartButton.resumeLabel) { [weak self] in self?.resume(); return true }] }
        if item.kind == .routine {
            actions = [NSAccessibilityCustomAction(name: item.done ? "Marcar como pendiente" : "Marcar como hecha") { [weak self] in self.map { $0.onToggle($0.item.id) }; return true }]
        }
        setAccessibilityCustomActions(actions)
        let size = bounds.size, right = min(size.width, placement.uncovered ?? size.width)
        // Pinned to the box's top-right padding (the disc 6 px in from the edge), level with the title; centred in a
        // one-row box. The hit area stays 24 px; in a short box it overhangs a little and the disc shrinks to fit.
        let hit = PlannerStartButton.hit
        play?.frame = NSRect(x: right - border - 4 - hit, y: placement.short ? (size.height - hit) / 2 : (bandLayout?.titleTop ?? border + 6) - 4, width: hit, height: hit)
        play?.discSize = min(PlannerStartButton.disc, max(12, size.height - 2 * border - 2))
        refreshPlay()
        play?.setAccessibilityLabel((finishable ? PlannerStartButton.finishLabel : finishedBlock ? (resumable ? PlannerStartButton.resumeLabel
            : PlannerStartButton.finishedLabel) : PlannerStartButton.startLabel) + " «\(item.title)»")
        if let check {
            // CSS: a 24 px check with margins −4 −2 −4 −4 in the title row.
            let top = placement.short ? (size.height - 24) / 2 : border + 6 - 4
            check.frame = NSRect(x: border + 11 - 4, y: top, width: 24, height: 24)
            check.done = item.done
            check.setAccessibilityLabel((item.done ? "Hecha: " : "Marcar como hecha: ") + item.title)
        }
        needsDisplay = true
    }
    /// The same as a click: a block or an event opens its card (never starts, finishes or resumes it; those are its
    /// custom actions); a routine toggles, as its check.
    override func accessibilityPerformPress() -> Bool {
        if item.kind == .block || item.kind == .event { onOpen(item.id); return true }
        if item.kind == .routine { onToggle(item.id); return true }
        return false
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point); return hit === self ? nil : hit
    }

    var titleFont: NSFont { item.kind == .routine || (item.done && item.kind != .routine) ? PlannerText.quietTitleFont : PlannerText.titleFont }
    var titleColor: NSColor { item.done && item.kind != .routine ? palette.muted : item.kind == .event ? palette.eventText : palette.foreground }
    /// Room the title leaves at its right for the start control, so showing it never covers or reflows the title.
    var controlReserve: CGFloat { startable || finishable || finishedBlock ? (play?.frame.width ?? 0) + 2 : 0 }
    /// Width available to the text after the routine check and, in a covered cascade, the next lane.
    var textInset: CGFloat { min(bounds.width, placement.uncovered ?? bounds.width) < 90 && item.kind != .routine ? 5 : 11 }
    var textWidth: CGFloat {
        let visible = min(bounds.width, placement.uncovered ?? bounds.width)
        return max(1, visible - 2 * (border + textInset))
    }

    override func draw(_ dirtyRect: NSRect) {
        defer {
            if related {
                let frame = NSBezierPath(continuousRect: bounds.insetBy(dx: 2, dy: 2), radius: 9)
                frame.lineWidth = 2; palette.active.setStroke(); frame.stroke()
                let y = bounds.midY - 5
                palette.active.setFill()
                NSBezierPath(roundedRect: NSRect(x: 3, y: y, width: 3, height: 10), xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
        if item.kind == .session { drawUnplanned(); return }
        let radius: CGFloat = item.kind == .routine ? 14 : 12
        let box = NSBezierPath(continuousRect: bounds.insetBy(dx: border / 2, dy: border / 2), radius: radius - border / 2)
        box.lineWidth = border
        switch item.kind {
        case .event, .routine: (item.color ?? (selected ? palette.active : palette.event)).setStroke()
        case .block: (item.active || selected ? palette.active : (item.color ?? palette.outline(item.depth))).setStroke()
        case .session: break
        }
        if item.stale { box.setLineDash([4.5, 3], count: 2, phase: 0); palette.event.setStroke() }
        box.stroke()
        if showsGrip {
            (item.color ?? palette.active).setFill()
            NSBezierPath(continuousRect: NSRect(x: bounds.midX - 14, y: bounds.maxY - 7, width: 28, height: 4), radius: 2).fill()
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(continuousRect: bounds.insetBy(dx: border, dy: border), radius: radius - border).addClip()
        drawText()
        drawDraftRow()
        NSGraphicsContext.restoreGraphicsState()
    }
    /// The text this box drew last, in its own coordinates: the overlay keeps the distraction edge off it, so a line
    /// never sits on the red mark (the edge stops where the text starts), and the now line breaks only around it.
    private(set) var textGuards: [NSRect] = []
    /// Where the now line breaks inside this box, in its coordinates: each piece of text it draws (measured by drawing
    /// it off screen, so it is what the box shows now) and its visible controls (▶/■/✓, the routine check, a draft row),
    /// with a little room around them. Elsewhere the line runs across the box.
    var lineGuards: [NSRect] {
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let scratch = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: scratch, flipped: true)
            if item.kind == .session { drawUnplanned() } else { drawText() }
            NSGraphicsContext.restoreGraphicsState()
        }
        var rects = textGuards
        if let play, !play.isHidden { rects.append(play.convert(play.discRect, to: self).insetBy(dx: -3, dy: -3)) }
        if let check, !check.isHidden { rects.append(check.frame) }
        if let row = draftRow { rects.append(row) }
        return rects.map { $0.intersection(bounds) }.filter { !$0.isEmpty }
    }
    private func guardText(x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) {
        guard width > 0 else { return }
        let rect = NSRect(x: x - 4, y: top, width: width + 8, height: height)
        // Pieces of one line join into one guard (the overlay's even-odd clip would reopen an overlap).
        if let last = textGuards.last, last.minY == rect.minY, last.maxX >= rect.minX { textGuards[textGuards.count - 1] = last.union(rect) }
        else { textGuards.append(rect) }
    }
    /// The active-task line a one-line box drew last (`PlannerText.compactActive`); nil when it drew its plain line.
    private(set) var compactShown: PlannerCompactLine?
    private func drawCompact(_ line: PlannerCompactLine, x: CGFloat, middle: CGFloat) {
        let top = middle - PlannerText.titleLine / 2, subTop = middle - PlannerText.subLine / 2
        var cursor = x
        func piece(_ text: String, _ font: NSFont, _ color: NSColor, height: CGFloat, top: CGFloat) {
            let width = PlannerText.width(text, font)
            guardText(x: cursor, top: middle - PlannerText.titleLine / 2, width: width, height: PlannerText.titleLine)
            PlannerText.draw(text, x: cursor, top: top, height: height, font: font, color: color)
            cursor += width
        }
        if let title = line.title {
            piece(title, titleFont, titleColor, height: PlannerText.titleLine, top: top)
            cursor = x + min(line.titleRoom, PlannerText.width(title, titleFont)) + PlannerCompactLine.gap
        }
        if !line.prefix.isEmpty { piece(line.prefix, PlannerText.subFont, palette.muted, height: PlannerText.subLine, top: subTop) }
        piece(line.task, PlannerText.bandActiveFont, palette.foreground, height: PlannerText.subLine, top: subTop)
        if let more = line.more {
            cursor += PlannerCompactLine.gap
            piece(more, PlannerText.subFont, palette.muted, height: PlannerText.subLine, top: subTop)
        }
    }
    private func drawText() {
        textGuards = []; compactShown = nil
        let x = border + textInset, routine = item.kind == .routine
        let status = item.stale ? "!" : item.writeStatus?.mark
        let statusWidth: CGFloat = status != nil && textWidth > controlReserve + 44 ? 16 : 0
        if let status, statusWidth > 0 {
            let top = placement.short ? (bounds.height - PlannerText.titleLine) / 2 : border + 6
            guardText(x: x, top: top, width: PlannerText.width(status, titleFont), height: PlannerText.titleLine)
            PlannerText.draw(status, x: x, top: top, height: PlannerText.titleLine, font: titleFont,
                color: item.writeStatus == .failed || item.stale ? palette.distraction : palette.foreground)
        }
        let titleX = routine ? x - 4 + 24 - 2 + 6 : x + statusWidth
        let titleWidth = max(1, textWidth - (titleX - x) - controlReserve)
        if let layout = bandLayout { drawParts(layout, x: titleX, titleWidth: titleWidth); return }
        var sub = sub
        if item.finished, item.subtitle == nil, PlannerText.width(sub.text, PlannerText.subFont) > textWidth,
           let figure = PlannerText.figure(item, now: now) { sub.text = figure }
        if placement.short {
            let top = border + 2, height = bounds.height - 2 * border - 4, middle = top + height / 2
            // The second part only beside a title that keeps some room; never cut at the box's edge. While a task is
            // typed into the box, its draft row takes the second part's place and the title keeps `draftTitleRoom`.
            // Focus distraction in a one-line box: a red pill with its time at the right, kept before the title's second part.
            let pill = draft == nil && PlannerText.focus(item) != nil ? focusPill(right: titleX + titleWidth, middle: middle, room: titleWidth - 12) : 0
            let lineWidth = titleWidth - pill
            let explicit = sub.explicit && draft == nil ? sub.text : nil
            let subText = explicit.flatMap { PlannerText.width($0, PlannerText.subFont) + 6 + 36 <= lineWidth ? $0 : nil }
            let subWidth = subText.map { PlannerText.width($0, PlannerText.subFont) } ?? 0
            // A running block whose task list does not fit on this line names its active task, the rest as «+N».
            compactShown = draft == nil && !(item.subtitle != nil && subText != nil)
                ? PlannerText.compactActive(item, width: lineWidth, titleFont: titleFont) : nil
            if let line = compactShown { drawCompact(line, x: titleX, middle: middle); return }
            let room = draft != nil ? draftTitleRoom : max(0, lineWidth - (subText == nil ? 0 : subWidth + 6))
            let title = PlannerText.compactTitle(item.title, width: room, font: titleFont)
            guardText(x: titleX, top: middle - PlannerText.titleLine / 2, width: PlannerText.width(title, titleFont), height: PlannerText.titleLine)
            PlannerText.draw(title, x: titleX, top: middle - PlannerText.titleLine / 2, height: PlannerText.titleLine, font: titleFont, color: titleColor)
            if let subText {
                let subX = titleX + min(room, PlannerText.width(title, titleFont)) + 6
                guardText(x: subX, top: middle - PlannerText.titleLine / 2, width: subWidth, height: PlannerText.titleLine)
                PlannerText.draw(subText, x: subX, top: middle - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
            }
            return
        }
        var y = border + 6
        let bottom = bounds.height - border - 4
        // A narrow column can fit a clock beside the play button and two full-width lines below it.
        // Leave the button anchored when the pointer enters the block.
        var lineX = titleX, lineWidth = titleWidth
        if controlReserve > 0, titleWidth < 54, draft == nil, bottom - y >= 22 + 2 * PlannerText.titleLine,
           PlannerText.width(item.title, titleFont) > titleWidth {
            let time = PlannerText.clock(item.start, calendar), label = status ?? time
            let width = PlannerText.width(label, PlannerText.subFont)
            if width <= textWidth - controlReserve {
                if statusWidth == 0 {
                    guardText(x: x, top: y, width: width, height: PlannerText.titleLine)
                    PlannerText.draw(label, x: x, top: y, height: PlannerText.titleLine, font: PlannerText.subFont,
                        color: status != nil ? palette.foreground : palette.muted)
                }
                lineX = x; lineWidth = textWidth; y += 22
            }
        }
        // Only whole lines: the title takes the rows that fit (at least one) and ends with «…» when it is cut; one line
        // while a task's draft takes the second line's place.
        // A block with focus distraction keeps one line under its title for it; with no room for that line, the
        // red pill of a one-line box goes on the title row.
        let reserve: CGFloat = PlannerText.focus(item) != nil ? PlannerText.subLine + 2 : 0
        let pill = draft == nil && reserve > 0 && bottom - y - PlannerText.titleLine - 2 < PlannerText.subLine
            ? focusPill(right: lineX + lineWidth, middle: y + PlannerText.titleLine / 2, room: lineWidth - 12) : 0
        let titleRows = draft != nil || pill > 0 ? 1 : max(1, Int((bottom - y - reserve) / PlannerText.titleLine))
        let titleLines = lineWidth - pill < 34 ? [PlannerText.compactTitle(item.title, width: lineWidth - pill, font: titleFont)]
            : PlannerText.wrap(item.title, width: lineWidth - pill, font: titleFont, maxLines: titleRows)
        // A routine's row is as tall as its check (16 px of margin box) and centres the title.
        let rowHeight = max(routine ? 16 : 0, CGFloat(titleLines.count) * PlannerText.titleLine)
        var lineTop = y + (rowHeight - CGFloat(titleLines.count) * PlannerText.titleLine) / 2
        for line in titleLines {
            guardText(x: lineX, top: lineTop, width: PlannerText.width(line, titleFont), height: PlannerText.titleLine)
            PlannerText.draw(line, x: lineX, top: lineTop, height: PlannerText.titleLine, font: titleFont, color: titleColor); lineTop += PlannerText.titleLine
        }
        y += rowHeight + 2
        guard draft == nil else { return }
        // A time range is one line or nothing; other second lines wrap into the whole rows left.
        let subRows = Int((bottom - y) / PlannerText.subLine)
        let range = sub.text == PlannerText.range(item, calendar)
        // A block keeps one figure line (its tasks are in its bands, or in that line when the box is too short).
        let subLines = subRows < 1 || (range && PlannerText.width(sub.text, PlannerText.subFont) > textWidth) ? []
            : PlannerText.wrap(sub.text, width: textWidth, font: PlannerText.subFont, maxLines: range || item.kind == .block ? 1 : subRows).filter { $0.count > 2 || !$0.hasSuffix("…") }
        let focus = PlannerText.focus(item)
        let focusLine = y + CGFloat(subLines.count + 1) * PlannerText.subLine <= bottom
        for (index, line) in subLines.enumerated() {
            // No room for the focus line: the last second line ends with it, short («Distracción · 2 min 2 s ›»); the
            // line is cut with «…» first so the tail is never lost.
            var line = line, tail: String?
            if focus != nil, !focusLine, index == subLines.count - 1 {
                let time = PlannerText.focusTime(item) + " ›", width = { PlannerText.width($0, PlannerText.subFont) }
                let options = [PlannerText.separator + "Distracción" + PlannerText.separator + time, PlannerText.separator + time]
                tail = options.first { width(line) + width($0) <= textWidth } ?? options[1]
                if width(line) + width(tail!) > textWidth { line = PlannerText.ellipsized(line, width: max(0, textWidth - width(tail!)), font: PlannerText.subFont) }
            }
            guardText(x: x, top: y, width: PlannerText.width(line + (tail ?? ""), PlannerText.subFont), height: PlannerText.subLine)
            PlannerText.draw(line, x: x, top: y, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
            if let tail {
                let used = PlannerText.width(line, PlannerText.subFont)
                PlannerText.draw(PlannerText.separator, x: x + used, top: y, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
                PlannerText.draw(String(tail.dropFirst(PlannerText.separator.count)), x: x + used + PlannerText.width(PlannerText.separator, PlannerText.subFont),
                                 top: y, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.distraction)
            }
            y += PlannerText.subLine
        }
        // The focus line takes the apps line's place: the apps are in the block's card.
        if let focus, focusLine {
            let time = PlannerText.focusTime(item) + " ›"
            let shown = [focus, "Distracción" + PlannerText.separator + time, time].first {
                PlannerText.width($0, PlannerText.focusFont) <= textWidth
            } ?? ""
            guardText(x: x, top: y, width: PlannerText.width(shown, PlannerText.focusFont), height: PlannerText.subLine)
            PlannerText.draw(shown, x: x, top: y, height: PlannerText.subLine,
                             font: PlannerText.focusFont, color: palette.distraction)
            return
        }
        // «TikTok 12 min · Xcode 30 min»: what was used, the distraction in its colour, while there is room.
        var cursor = x
        let gap = PlannerText.width(PlannerText.separator, PlannerText.subFont)
        guard y + PlannerText.subLine <= bottom else { return }
        for (index, part) in PlannerText.apps(item).enumerated() {
            let text = (index > 0 ? PlannerText.separator : "") + part.text
            let room = x + textWidth - cursor
            guard room > gap + 12 else { break }
            let shown = PlannerText.ellipsized(text, width: room, font: PlannerText.subFont)
            guardText(x: cursor, top: y, width: PlannerText.width(shown, PlannerText.subFont), height: PlannerText.subLine)
            PlannerText.draw(shown, x: cursor, top: y, height: PlannerText.subLine, font: PlannerText.subFont,
                             color: part.distraction ? palette.distraction : palette.muted)
            cursor += PlannerText.width(shown, PlannerText.subFont)
            if shown != text { break }
        }
    }
    /// The red pill of a one-line box with focus distraction: «● 1 min 43 s», right-aligned at `right` and centred on
    /// `middle`. Returns the width it takes with its gap (0 when it does not fit in `room`).
    private func focusPill(right: CGFloat, middle: CGFloat, room: CGFloat) -> CGFloat {
        let text = PlannerText.focusTime(item), font = PlannerText.focusFont
        let width = 6 + 6 + 4 + PlannerText.width(text, font) + 7, height: CGFloat = 16
        guard width <= room else { return 0 }
        let rect = NSRect(x: right - width, y: middle - height / 2, width: width, height: height)
        guardText(x: rect.minX, top: rect.minY, width: rect.width, height: rect.height)
        palette.distraction.withAlphaComponent(0.16).setFill(); NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
        palette.distraction.setFill(); NSBezierPath(ovalIn: NSRect(x: rect.minX + 6, y: rect.midY - 3, width: 6, height: 6)).fill()
        PlannerText.draw(text, x: rect.minX + 16, top: rect.minY, height: height, font: font, color: palette.distraction)
        return width + 6
    }
    /// Where a block with tasks draws: its title row, its summary line when there is room for it, and the rows (with
    /// the draft's row while a task is typed into it). The distraction is told in the rows and the summary, so there
    /// is no apps line under them. nil when the box is too short for one row under its title.
    /// Rows start this far inside the box's edge (its outline included).
    static let rowInset: CGFloat = 6
    struct BandLayout {
        var titleTop: CGFloat, subTop: CGFloat?, area: NSRect, bands: PlannerBands
    }
    /// The block has been worked on (running, finished or done): its summary says so.
    var started: Bool { item.active || item.done || item.finished }
    /// A block under 90 min keeps its title 3 px from the outline, so its rows get the room.
    var shortBand: Bool { item.kind == .block && PlannerText.minutes(item.start, item.end) < 90 }
    var bandLayout: BandLayout? {
        guard item.kind == .block, !item.parts.isEmpty || draft != nil, !placement.short else { return nil }
        let visible = min(bounds.width, placement.uncovered ?? bounds.width)
        // The title (and the control level with it) starts 3 px from the outline in a block under 90 min with rows.
        let titleTop = border + (shortBand && !item.parts.isEmpty ? 3 : 6)
        let first = titleTop + PlannerText.titleLine + (shortBand ? 0 : 2), line = PlannerText.subLine + 1
        // Plain rows end 4 px above the outline; tight rows (their bar flush with their bottom) 1 px.
        let roomy = bounds.height - border - 4, tight = bounds.height - border - 1
        guard tight - first >= PlannerBands.compactRow else { return nil }
        let slots = item.parts.count + (draft != nil ? 1 : 0)
        func room(_ sub: Bool, _ compact: Bool) -> CGFloat { (compact ? tight : roomy) - first - (sub ? line : 0) }
        func all(_ sub: Bool, _ compact: Bool) -> Bool {
            (!sub || !item.parts.isEmpty) && PlannerBands.height(slots, row: compact ? PlannerBands.compactRow : PlannerBands.row,
                gap: compact ? PlannerBands.compactGap : PlannerBands.gap) <= room(sub, compact)
        }
        // Every row before the summary, and every row at 22 px before tighter ones; «+N» only when even 17 px rows do
        // not fit. A started (or drafting) block of 90 min or more keeps its summary as long as one row fits with it.
        let keepsSummary = (started || draft != nil) && !shortBand
        let order: [(Bool, Bool)] = keepsSummary ? [(true, false), (true, true), (false, false), (false, true)]
            : [(true, false), (false, false), (false, true)]
        var choice = order.first { all($0.0, $0.1) }
        if choice == nil { choice = keepsSummary && room(true, true) >= PlannerBands.compactRow ? (true, true) : (false, true) }
        let (showSub, compact) = choice!
        let top = first + (showSub ? line : 0)
        let inset = Self.rowInset - 1 + border
        let area = NSRect(x: inset, y: top, width: max(1, visible - 2 * inset), height: (compact ? tight : roomy) - top)
        return BandLayout(titleTop: titleTop, subTop: showSub ? first : nil, area: area,
                          bands: PlannerBands.layout(item.parts, in: area, draft: draft != nil, compact: compact))
    }
    /// A task being added to this block: its minutes, and whether it already takes its title (false while dragged).
    struct Draft: Equatable { var minutes: Int, editing: Bool }
    var draft: Draft? { didSet { if draft != oldValue { refreshPlay(); needsDisplay = true } } }
    /// The draft's row in the box: in the list when the box has one; otherwise it is typed in place of the second
    /// line (under the title in a box of two lines, beside the title in a one-row box), never over the title.
    var draftRow: NSRect? {
        guard draft != nil else { return nil }
        if let row = bandLayout?.bands.draftRect { return row }
        let width = min(bounds.width, placement.uncovered ?? bounds.width)
        if placement.short {
            let left = border + 11 + draftTitleRoom + 6
            return NSRect(x: left, y: border + 2, width: max(1, width - border - 3 - left), height: max(1, bounds.height - 2 * border - 4))
        }
        let top = border + 6 + PlannerText.titleLine + 1
        return NSRect(x: border + 5, y: top, width: max(1, width - 2 * (border + 5)), height: max(1, min(PlannerBands.row, bounds.height - border - 2 - top)))
    }
    /// The title's room in a one-row box while a task is typed beside it: its whole width up to 40 % of the line.
    var draftTitleRoom: CGFloat { min(PlannerText.width(item.title, titleFont), max(40, textWidth * 0.4)) }
    /// Inside the draft's row: the title field and «↵ añadir tarea · esc cancelar» at the right, only while the field
    /// keeps at least 64 px.
    func draftParts(hint: CGFloat) -> (field: NSRect, minutes: NSRect?, hint: NSRect?)? {
        guard let row = draftRow, let draft else { return nil }
        var right = row.maxX - 8
        let fieldLeft = row.minX + 7
        var hintRect: NSRect?
        if draft.editing, right - hint - 8 - fieldLeft >= 64 {
            hintRect = NSRect(x: right - hint, y: row.minY, width: hint, height: row.height); right -= hint + 8
        }
        let height = min(row.height, PlannerText.titleLine + 2)
        let field = NSRect(x: fieldLeft, y: row.minY + (row.height - height) / 2, width: max(1, right - fieldLeft), height: height)
        return (field, nil, hintRect)
    }
    /// The draft's row: a faint accent ground (no outline of its own inside the block's), «Nueva tarea» until it is typed.
    private func drawDraftRow() {
        guard let row = draftRow, let draft else { return }
        palette.startFill.setFill(); NSBezierPath(continuousRect: row, radius: 5).fill()
        if !draft.editing {
            let label = PlannerText.ellipsized("Nueva tarea", width: row.width - 14, font: PlannerText.subFont)
            PlannerText.draw(label, x: row.minX + 7, top: row.midY - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.foreground)
        }
    }
    private func drawParts(_ layout: BandLayout, x: CGFloat, titleWidth: CGFloat) {
        let title = PlannerText.ellipsized(item.title, width: titleWidth, font: titleFont)
        guardText(x: x, top: layout.titleTop, width: PlannerText.width(title, titleFont), height: PlannerText.titleLine)
        PlannerText.draw(title, x: x, top: layout.titleTop, height: PlannerText.titleLine, font: titleFont, color: titleColor)
        if let top = layout.subTop { drawSummary(x: x, top: top) }
        let inline = layout.bands.moreRect == nil ? layout.bands.more : 0
        for (index, band) in layout.bands.bands.enumerated() {
            drawBand(band.part, in: band.rect, more: index == layout.bands.bands.count - 1 ? inline : 0)
        }
        if let rect = layout.bands.moreRect, layout.bands.more > 0 {
            let text = PlannerText.ellipsized("+\(layout.bands.more) " + (layout.bands.more == 1 ? "tarea" : "tareas"), width: rect.width - 12, font: PlannerText.subFont)
            guardText(x: rect.minX + 6, top: rect.minY, width: PlannerText.width(text, PlannerText.subFont), height: rect.height)
            PlannerText.draw(text, x: rect.minX + 6, top: rect.minY, height: rect.height, font: PlannerText.subFont, color: palette.muted)
        }
    }
    /// The block's second line: its plain figure («En curso · 25 min de 1 h», the range before it starts).
    private func drawSummary(x: CGFloat, top: CGFloat) {
        var plain = item; plain.subtitle = nil
        let text = PlannerText.ellipsized(PlannerText.sub(plain, now: now, calendar: calendar).text, width: textWidth, font: PlannerText.subFont)
        guardText(x: x, top: top, width: PlannerText.width(text, PlannerText.subFont), height: PlannerText.subLine)
        PlannerText.draw(text, x: x, top: top, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
    }
    /// One task: a row with its title (and «+N» when the hidden tasks have no line of their own). The task in focus of
    /// the running block is semibold with a 3 px accent tick at its left; a done one is quiet with «✓».
    private func drawBand(_ part: PlannerBlockPart, in rect: NSRect, more: Int) {
        let focused = part.active && item.active
        if focused {
            let tick = NSRect(x: rect.minX, y: rect.minY + 2, width: 3, height: max(4, rect.height - 4))
            textGuards.append(tick.insetBy(dx: -2, dy: 0))
            palette.active.setFill(); NSBezierPath(continuousRect: tick, radius: 1.5).fill()
        }
        let top = rect.midY - PlannerText.subLine / 2
        let font = focused ? PlannerText.bandActiveFont : PlannerText.bandFont, inner = rect.width - 12
        let badge = more > 0 ? "  +\(more)" : nil
        let badgeWidth = badge.map { PlannerText.width($0, PlannerText.subFont) } ?? 0
        let title = PlannerText.ellipsized((part.done ? "✓ " : "") + part.title, width: inner - badgeWidth, font: font)
        guardText(x: rect.minX + 6, top: top, width: PlannerText.width(title, font), height: PlannerText.subLine)
        PlannerText.draw(title, x: rect.minX + 6, top: top, height: PlannerText.subLine, font: font, color: part.done ? palette.muted : palette.foreground)
        if let badge {
            guardText(x: rect.maxX - 6 - badgeWidth, top: top, width: badgeWidth, height: PlannerText.subLine)
            PlannerText.draw(badge, x: rect.maxX - 6 - badgeWidth, top: top, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
        }
    }
    /// The title on the fill, and «13:05 – 13:50 · 45 min» below it when there is room (one line otherwise), cut with «…».
    private func drawUnplanned() {
        textGuards = []
        palette.fill(item.depth).setFill(); NSBezierPath(continuousRect: bounds, radius: 7).fill()
        guard bounds.height >= 14 else { return }
        // Only the part a later cascaded lane leaves uncovered carries text.
        let width = max(1, min(bounds.width, placement.uncovered ?? bounds.width) - 16), tall = bounds.height >= 36
        // Focus distraction in a deep session: the red pill at the title row's right, as in a one-line block.
        let pill = PlannerText.focus(item) == nil ? 0
            : focusPill(right: 8 + width, middle: 4 + (tall ? PlannerText.titleLine : 14) / 2, room: width - 12)
        let titleWidth = max(1, width - pill)
        if tall {
            let title = PlannerText.ellipsized(item.title, width: titleWidth, font: PlannerText.titleFont)
            let sub = PlannerText.ellipsized(PlannerText.unplannedSub(item, calendar), width: width, font: PlannerText.subFont)
            guardText(x: 8, top: 4, width: PlannerText.width(title, PlannerText.titleFont), height: PlannerText.titleLine)
            guardText(x: 8, top: 4 + PlannerText.titleLine, width: PlannerText.width(sub, PlannerText.subFont), height: PlannerText.subLine)
            PlannerText.draw(title, x: 8, top: 4, height: PlannerText.titleLine, font: PlannerText.titleFont, color: palette.foreground)
            PlannerText.draw(sub, x: 8, top: 4 + PlannerText.titleLine, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
        } else {
            let text = PlannerText.ellipsized(PlannerText.unplanned(item), width: titleWidth, font: PlannerText.labelFont)
            guardText(x: 8, top: 4, width: PlannerText.width(text, PlannerText.labelFont), height: 14)
            (text as NSString).draw(at: NSPoint(x: 8, y: 4), withAttributes: [.font: PlannerText.labelFont, .foregroundColor: palette.foreground])
        }
    }
}

/// Distraction marks, deadlines and the now line, over the boxes; it never takes the mouse.
final class PlannerOverlay: NSView {
    weak var grid: PlannerGrid?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let grid else { return }
        let palette = grid.palette
        // The distraction edge stops under the boxes' text (the lines each box drew); only an edge that meets text is clipped.
        func around(_ rect: NSRect, _ guards: [NSRect], draw: () -> Void) {
            let hits = guards.filter { $0.intersects(rect) }
            guard !hits.isEmpty else { draw(); return }
            NSGraphicsContext.saveGraphicsState()
            let open = NSBezierPath(rect: rect); open.windingRule = .evenOdd
            hits.forEach { open.append(NSBezierPath(continuousRect: $0, radius: 3)) }
            open.addClip(); draw()
            NSGraphicsContext.restoreGraphicsState()
        }
        // Distraction over the fill: no ground and no stripes, only a bar on the left.
        for placement in grid.placements where !placement.distractions.isEmpty {
            let view = grid.itemViews[placement.item.id]
            let guards = view.map { view in view.textGuards.map { convert($0, from: view) } } ?? []
            for rect in placement.distractions where rect.intersects(dirtyRect) {
                let edge = NSRect(x: rect.minX, y: rect.minY, width: 3, height: rect.height)
                around(edge, guards) { palette.distractionMark.setFill(); edge.fill() }
            }
        }
        // With task rows the box is theirs: a pause is a grey bar on its left edge (its hours in the help tag).
        for placement in grid.placements where !placement.item.parts.isEmpty && !placement.pauses.isEmpty {
            let view = grid.itemViews[placement.item.id]
            let guards = view.map { view in view.textGuards.map { convert($0, from: view) } } ?? []
            for pause in placement.pauses where pause.rect.intersects(dirtyRect) {
                let edge = NSRect(x: pause.rect.minX, y: pause.rect.minY, width: 3, height: pause.rect.height)
                around(edge, guards) {
                    palette.muted.setFill()
                    var y = edge.minY
                    while y < edge.maxY {
                        NSRect(x: edge.minX, y: y, width: edge.width, height: min(4, edge.maxY - y)).fill()
                        y += 7
                    }
                }
            }
        }
        let geometry = grid.geometry, state = grid.state
        drawDeadlines(geometry, state, palette)
        if let now = grid.nowLine {
            palette.now.setFill()
            now.segments.forEach { $0.fill() }
            NSBezierPath(ovalIn: NSRect(x: now.dot.x - 4, y: now.dot.y - 4, width: 8, height: 8)).fill()
            if let label = grid.nowLabel {
                (label.text as NSString).draw(at: label.rect.origin, withAttributes: [.font: PlannerGrid.nowFont, .foregroundColor: palette.nowText])
            }
        }
        grid.drawDropPreview()
    }
    /// Each deadline: a dashed line across its day at its hour with «Entrega · título» above it; warning colour
    /// when its free time no longer covers it. It is a mark, never a block: it takes no room from the items.
    func drawDeadlines(_ geometry: PlannerGeometry, _ state: PlannerState, _ palette: PlannerPalette) {
        let font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        var labels: [NSRect] = []
        for deadline in state.deadlines {
            guard let day = geometry.dayIndex(deadline.at) else { continue }
            let y = min(geometry.y(deadline.at, day: day), geometry.y(hour: Double(geometry.lastHour)) - 1)
            let x = geometry.columnX(day) + 1, width = geometry.columnWidth - 1
            let color = deadline.risk ? palette.deadlineRiskLine : palette.muted
            let occupied = (grid?.placements ?? []).filter { $0.day == day }.map { $0.frame } + labels
            let band = NSRect(x: x, y: y - 1, width: width, height: 2)
            let covered = occupied.contains { $0.intersects(band) }
            let line = NSBezierPath(); line.move(to: NSPoint(x: x, y: y)); line.line(to: NSPoint(x: x + (covered ? 5 : width), y: y))
            line.lineWidth = 1.5; line.setLineDash([5, 3], count: 2, phase: 0); color.setStroke(); line.stroke()
            let options = [y - 14, y + 2, y - 30, y + 18].map { NSRect(x: x + 3, y: $0, width: width - 6, height: 13) }
            guard let box = options.first(where: { box in bounds.contains(box) && !occupied.contains { $0.intersects(box) } }) else { continue }
            labels.append(box)
            let named = deadline.title.localizedLowercase.hasPrefix("entrega ")
            let name = width <= 128 ? "⚑ " + deadline.title : (named ? deadline.title : "Entrega · " + deadline.title)
            PlannerText.draw(PlannerText.compactTitle(name, width: box.width, font: font), x: box.minX, top: box.minY, height: 13, font: font, color: color)
        }
    }
}

/// Hour grid with the items of the visible days, what really happened and the drag drafts.
final class PlannerGrid: NSView, NSViewToolTipOwner, PointerCursor {
    enum Gesture {
        case create(day: Int, from: Date, to: Date)
        case move(id: String, grab: TimeInterval, start: Date, end: Date)
        /// `top`: the start moves (the block grows or shrinks upwards); otherwise the end does.
        case resize(id: String, start: Date, end: Date, top: Bool)
    }
    var state: PlannerState
    var palette: PlannerPalette { didSet { itemViews.values.forEach { $0.palette = palette }; needsDisplay = true; overlay.needsDisplay = true } }
    private(set) var geometry: PlannerGeometry
    private(set) var placements: [PlannerPlacement] = []
    private(set) var itemViews: [String: PlannerItemView] = [:]
    private(set) var gesture: Gesture?
    var previewDrop: ((String, Date, String?) -> PlannerDropPreview?)?
    private(set) var dropTime: Date?
    private(set) var dropPreview: PlannerDropPreview?
    private var dropKey: (id: String, date: Date, block: String?)?
    let overlay = PlannerOverlay()
    private var moved = false
    private(set) var hoveredID: String?
    /// The block or event last clicked (BloqueGestos): shortcuts and the context menu act on it.
    private(set) var selectedID: String?
    /// The block that shows its resize grip (see `PlannerItemView.grip`).
    private(set) var gripID: String?
    /// The first step of a drag that moves, resizes or creates: the caller folds what an earlier gesture left (its toast).
    var onGestureBegan: () -> Void = {}
    /// The item under the press that did not move: a click opens it.
    private var pressedID: String?
    /// ⌥ held when the move began: dropping leaves a copy.
    private(set) var copying = false
    /// Where the moved block was, drawn as a dashed ghost while it moves.
    private(set) var ghost: (frame: NSRect, title: String)?
    /// The new block waiting for its title (BloqueGestos 3).
    var draft: (start: Date, end: Date)?
    /// What the draft notes instead of a new block (nil: a block).
    var draftLog: PlannerLog?
    /// The own block the draft adds a task to (nil for a new block).
    var draftBlock: String?
    let draftField = NSTextField(), draftHint = PlannerDraftHint()
    /// The pointer's last time slot, where ⌘V pastes.
    private(set) var pointerTime: Date?
    var onStart: (String) -> Void = { _ in }, onToggleRoutine: (String) -> Void = { _ in }
    /// ■ on the running block (its id): the caller finishes its session.
    var onFinish: (String) -> Void = { _ in }
    /// ↻ on a finished block (its id): the caller reopens its session.
    var onResume: (String) -> Void = { _ in }
    /// `c` with focus on the calendar: opens an inline block draft on the next free slot.
    var onQuickCreate: () -> Void = {}
    /// ⇧ held at the press or during the drag of a new block (or at a double click) allows overlapping what is there.
    var createAllowsOverlap = false
    var onCreateBlock: (Date, Date, String, Bool) -> Void = { _, _, _, _ in }, onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }
    var onDropTask: (String, Date) -> Void = { _, _ in }
    /// A task dropped on an own block: task id and block id.
    var onDropTaskInBlock: (String, String) -> Void = { _, _ in }
    /// A task typed into a block's draft: the block's id, its title and its minutes of attention.
    var onCreateTaskInBlock: (String, String, Int) -> Void = { _, _, _ in }
    var onLog: (Date, Date, String, PlannerLog) -> Void = { _, _, _, _ in }
    var onOpen: (String) -> Void = { _ in }, onEdit: (String) -> Void = { _ in }, onDuplicate: (String) -> Void = { _ in }
    var onCopy: (String) -> Void = { _ in }, onPaste: (Date) -> Void = { _ in }, onDelete: (String) -> Void = { _ in }
    var onColor: (String, String) -> Void = { _, _ in }, onCopyMove: (String, Date, Date) -> Void = { _, _, _ in }
    var onDeselect: () -> Void = {}
    /// Whether ⌘V has a block to paste (the caller's clipboard).
    var canPaste: () -> Bool = { false }
    /// Whether an own item's event fields can change (its card's `editable`): a worked block keeps its list, ↻ and ■,
    /// but its menu offers no Editar, Duplicar, Color or Eliminar.
    var fieldsEditable: (String) -> Bool = { _ in true }
    /// ↵ or VoiceOver's press on a block: opens its card with the keyboard focus inside it (a click opens it too, but
    /// leaves the focus on the calendar).
    var onOpenFocused: (String) -> Void = { _ in }
    /// A block's card is open over the calendar: ⌫ does not delete the selected block then.
    var detailOpen: () -> Bool = { false }
    override var isFlipped: Bool { true }

    init(state: PlannerState, palette: PlannerPalette) {
        self.state = state; self.palette = palette; geometry = PlannerGeometry(state: state, width: 0)
        super.init(frame: .zero)
        overlay.grid = self; addSubview(overlay)
        setUpDraft()
        registerForDraggedTypes([PlannerPasteboard.task])
        setAccessibilityRole(.group); setAccessibilityLabel("Calendario")
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ state: PlannerState) {
        dropKey = nil
        self.state = state; gesture = nil; ghost = nil
        if let id = selectedID, !state.items.contains(where: { $0.id == id }) { selectedID = nil }
        relayout()
    }
    func relayout() {
        geometry = PlannerGeometry(state: state, width: bounds.width)
        var items = state.items
        // The moving block shows its new hours («16:00 – 17:30»; resizing adds the duration).
        let clock = { (start: Date, end: Date) in PlannerText.clock(start, self.state.calendar) + " – " + PlannerText.clock(end, self.state.calendar) }
        if case let .move(id, _, start, end)? = gesture, let index = items.firstIndex(where: { $0.id == id }) {
            items[index].start = start; items[index].end = end; items[index].subtitle = clock(start, end)
        }
        if case let .resize(id, start, end, _)? = gesture, let index = items.firstIndex(where: { $0.id == id }) {
            items[index].start = start; items[index].end = end
            items[index].subtitle = clock(start, end) + PlannerText.separator + PlannerText.duration(Int(end.timeIntervalSince(start) / 60))
        }
        let previous = placements
        placements = geometry.placements(items, mode: state.mode)
        // While a block moves or resizes, only what changed is laid out and drawn again: the old and new frames of
        // every placement that differs (its fills, distraction and shadow included) and the ghost.
        var dirty = NSRect.null, added = false
        var reused: [String: PlannerItemView] = [:]
        for placement in placements {
            let view: PlannerItemView
            if let existing = itemViews[placement.item.id], existing.item.kind == placement.item.kind {
                if existing.placement != placement || existing.now != state.now || existing.calendar != state.calendar {
                    dirty = dirty.union(existing.placement.reach).union(placement.reach)
                    existing.now = state.now; existing.calendar = state.calendar; existing.placement = placement
                }
                view = existing
            } else {
                view = PlannerItemView(placement, palette: palette, now: state.now, calendar: state.calendar)
                view.onStart = { [weak self] in self?.onStart($0) }
                view.onFinish = { [weak self] in self?.onFinish($0) }
                view.onResume = { [weak self] in self?.onResume($0) }
                view.onOpen = { [weak self] id in self?.select(id); self?.onOpenFocused(id) }
                view.onToggle = { [weak self] in self?.onToggleRoutine($0) }
                dirty = dirty.union(placement.reach); added = true
            }
            view.hovered = placement.item.id == hoveredID
            view.selected = placement.item.id == selectedID
            view.next = placement.item.id == nextID
            view.grip = placement.item.id == gripID
            reused[placement.item.id] = view
        }
        for (id, view) in itemViews where reused[id] !== view { dirty = dirty.union(view.placement.reach); view.removeFromSuperview() }
        // Placement order is drawing order: sessions under the boxes, later lanes on top; all under the overlay.
        if added || placements.map(\.item.id) != previous.map(\.item.id) {
            for placement in placements { addSubview(reused[placement.item.id]!, positioned: .below, relativeTo: overlay) }
        }
        itemViews = reused
        overlay.frame = bounds
        layoutDraft()
        if gesture == nil {
            removeAllToolTips()
            for placement in placements { addToolTip(placement.frame, owner: self, userData: nil) }
            for (_, rect) in geometry.activityRects(state.activity) { addToolTip(rect, owner: self, userData: nil) }
        }
        if gesture != nil, !(gesture.map { if case .create = $0 { return true }; return false } ?? false) {
            if let ghost { dirty = dirty.union(ghost.frame.insetBy(dx: -2, dy: -2)) }
            if !dirty.isNull { setNeedsDisplay(dirty); overlay.setNeedsDisplay(dirty) }
        } else {
            needsDisplay = true; overlay.needsDisplay = true
        }
    }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size; super.setFrameSize(newSize); if changed { relayout() }
    }
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        if let tip = placement(at: point).flatMap({ itemViews[$0.item.id]?.toolTip }) { return tip }
        return geometry.activityRects(state.activity).last { $0.rect.contains(point) }.map { PlannerText.activity($0.activity, state.calendar) } ?? ""
    }
    func placement(at point: NSPoint) -> PlannerPlacement? { placements.last { $0.frame.contains(point) } }
    /// The now line across today's column. It runs across the boxes too (their outline and their empty room) and
    /// breaks only around what it would cross out: each box's text and controls (title, summary, task rows, ▶/■, the
    /// routine check; `PlannerItemView.lineGuards`) and the activity strip, whose text starts at its edge (2 px gap).
    /// The dot stays at the column's left edge. nil when now is off the visible days or hours.
    static let nowGap: CGFloat = 2
    var nowLine: (segments: [NSRect], dot: NSPoint)? {
        guard let day = geometry.dayIndex(state.now) else { return nil }
        let y = geometry.y(state.now, day: day), x = geometry.columnX(day) + 1
        guard y >= geometry.y(hour: Double(geometry.firstHour)), y <= geometry.y(hour: Double(geometry.lastHour)) else { return nil }
        let line = NSRect(x: x, y: y, width: geometry.columnWidth - 1, height: 1.5)
        func crosses(_ rect: NSRect) -> Bool { rect.minY - 1 <= line.maxY && rect.maxY + 1 >= line.minY }
        var guards: [NSRect] = []
        for placement in placements where placement.day == day && crosses(placement.frame) {
            guard let view = itemViews[placement.item.id] else { continue }
            // A box covered by a later lane shows only its uncovered part: its text is cut there too.
            let shown = NSRect(x: view.frame.minX, y: view.frame.minY,
                               width: min(view.frame.width, placement.uncovered ?? view.frame.width), height: view.frame.height)
            guards += view.lineGuards.map { convert($0, from: view).intersection(shown) }.filter { !$0.isEmpty && crosses($0) }
                .map { $0.insetBy(dx: -Self.nowGap, dy: 0) }
        }
        guards += geometry.activityRects(state.activity).map(\.rect).filter(crosses).map { $0.insetBy(dx: -Self.nowGap, dy: 0) }
        let gaps = guards.map { ($0.minX, $0.maxX) }.sorted { $0.0 < $1.0 }
        var segments: [NSRect] = [], cursor = line.minX
        for (left, right) in gaps {
            if left > cursor { segments.append(NSRect(x: cursor, y: y, width: min(left, line.maxX) - cursor, height: 1.5)) }
            cursor = max(cursor, right)
            if cursor >= line.maxX { break }
        }
        if cursor < line.maxX { segments.append(NSRect(x: cursor, y: y, width: line.maxX - cursor, height: 1.5)) }
        // A sliver between two pieces of text reads as a speck, not a line.
        return (segments.filter { $0.width >= 3 || $0.minX <= line.minX + 0.5 }, NSPoint(x: x, y: y))
    }
    /// «14:23» in the hour gutter, level with the now line and right-aligned like the hour labels (small, semibold,
    /// tabular digits, `PlannerPalette.nowText`); the hour label it would touch gives way to it. nil when now is not on
    /// the grid or the gutter has no room for it.
    static let nowFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    var nowLabel: (text: String, rect: NSRect)? {
        guard let now = nowLine else { return nil }
        let text = PlannerText.clock(state.now, state.calendar)
        let width = ceil(PlannerText.width(text, Self.nowFont)), height = ceil(Self.nowFont.ascender - Self.nowFont.descender)
        let rect = NSRect(x: PlannerGeometry.gutter - 8 - width, y: (now.dot.y + 0.75 - height / 2).rounded(), width: width, height: height)
        guard rect.minX >= 2, rect.minY >= 0, rect.maxY <= bounds.height else { return nil }
        return (text, rect)
    }
    /// The hour labels of the gutter that are drawn (24:00 has none): each with its rect, without the one the now label covers.
    var hourLabels: [(hour: Int, rect: NSRect)] {
        let attributes: [NSAttributedString.Key: Any] = [.font: PlannerText.labelFont]
        let now = nowLabel?.rect.insetBy(dx: 0, dy: -2)
        return (geometry.firstHour..<geometry.lastHour).compactMap { hour in
            let size = ("\(hour):00" as NSString).size(withAttributes: attributes)
            let rect = NSRect(x: PlannerGeometry.gutter - 8 - size.width, y: geometry.y(hour: Double(hour)) - 7, width: size.width, height: size.height)
            return now.map { rect.intersects($0) } == true ? nil : (hour, rect)
        }
    }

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
        // ▶ comes and goes with the hover: the now line breaks around it.
        needsDisplay = true; overlay.needsDisplay = true
    }
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hover(at: point); pointerTime = geometry.time(at: point)?.date
        (pointerCursor(at: point) ?? .arrow).set()
    }
    /// The edges of an own block resize; what can be clicked or moved (blocks, events, routines) takes the hand.
    func pointerCursor(at point: NSPoint) -> NSCursor? {
        if edge(at: point) != nil { return .resizeUpDown }
        if placement(at: point) == nil, activity(at: point) != nil { return .pointingHand }
        guard let item = placement(at: point)?.item, item.editable || [.block, .event].contains(item.kind) else { return nil }
        return .pointingHand
    }

    /// The edge of an own block under the pointer: true for the top, false for the bottom. A short block keeps only
    /// its bottom edge, so it can still be grabbed to move.
    func edge(at point: NSPoint) -> Bool? {
        guard let hit = placement(at: point) ?? placement(at: NSPoint(x: point.x, y: point.y - 2)),
              hit.item.editable, [.block, .event, .routine].contains(hit.item.kind) else { return nil }
        // A finished block's freed hours are free time: its bottom edge there resizes nothing; its worked part keeps
        // the plan of a worked session as it was (no move, no resize).
        if inFreedTime(hit, point) || worked(hit.item) { return nil }
        if point.y >= hit.frame.maxY - 6 && point.y <= hit.frame.maxY + 2 { return false }
        if hit.frame.height >= 24, point.y >= hit.frame.minY - 2 && point.y <= hit.frame.minY + 6 { return true }
        return nil
    }
    override func mouseExited(with event: NSEvent) { hover(at: nil); Pointer.update(event) }
    /// Whether `point` falls in `hit`'s freed hours (`PlannerItem.freedFrom`): after a finished block's session, where
    /// the planner treats the time as free for every gesture (press and drag, double click, drop).
    func inFreedTime(_ hit: PlannerPlacement, _ point: NSPoint) -> Bool {
        guard let freed = hit.item.freedFrom else { return false }
        return geometry.instant(day: hit.day, y: point.y) >= freed
    }
    /// A finished block (its session ended with ■): on its worked part a click or a double click opens its card and a
    /// drag does nothing (never moves or resizes what was worked); ↻ is the explicit way back into it.
    func worked(_ item: PlannerItem) -> Bool { item.kind == .block && item.finished && !item.active }

    // MARK: select, create, move, resize
    override var acceptsFirstResponder: Bool { true }
    /// With the keyboard on the calendar, the focus ring hugs the selected box (or the visible grid with none).
    override var focusRingMaskBounds: NSRect { selectedID.flatMap { itemViews[$0]?.frame } ?? visibleRect.insetBy(dx: 3, dy: 3) }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 6, yRadius: 6).fill() }
    func select(_ id: String?, grip: Bool = true) {
        showGrip(grip ? id : nil)
        guard id != selectedID else { return }
        selectedID = id; for (key, view) in itemViews { view.selected = key == id }
        noteFocusRingMaskChanged()
        needsDisplay = true; overlay.needsDisplay = true
    }
    func showGrip(_ id: String?) {
        guard id != gripID else { return }
        gripID = id; for (key, view) in itemViews { view.grip = key == id }
    }
    /// Whether the press has turned into a drag yet (`onGestureBegan` runs once per gesture).
    private var began = false
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil); moved = false; began = false; pressedID = nil; copying = false
        if draft != nil { commitDraft(more: false) }
        window?.makeFirstResponder(self)
        guard let slot = geometry.time(at: point) else { return }
        pointerTime = slot.date
        // A finished block's freed hours are free time, resolved before anything else: a drag there draws a new block
        // (never moves or resizes the finished one) and a double click drafts one. A plain click still opens its card,
        // as on its worked part; ↻ (the start control) keeps its own press.
        let fromControl = superview.map { hitTest(convert(point, to: $0)) is PlannerStartButton } ?? false
        if let hit = placement(at: point), !fromControl, inFreedTime(hit, point) {
            if event.clickCount == 2 { gesture = nil; pressedID = nil; select(nil); onDeselect(); beginFreeDraft(day: slot.day, point: point, shift: event.modifierFlags.contains(.shift)); return }
            pressedID = hit.item.id
            createAllowsOverlap = event.modifierFlags.contains(.shift)
            let from = freeStart(day: slot.day, geometry.atNow(slot.date))
            gesture = .create(day: slot.day, from: from, to: from)
            return
        }
        if let hit = placement(at: point) {
            let item = hit.item
            // The worked part of a finished block: one or two clicks open its card (on mouse up), a drag does nothing.
            if worked(item) { gesture = nil; pressedID = item.id; return }
            // A double click inside an own block adds a task to it: never a new event over it.
            if event.clickCount == 2, let block = taskBlock(day: hit.day, at: slot.date), block.item.id == item.id {
                gesture = nil; select(nil); onDeselect()
                beginTaskDraft(block, at: geometry.snap(day: hit.day, y: point.y, rule: .down)); return
            }
            if item.kind == .block || item.kind == .event { pressedID = item.id }
            guard item.editable, [.block, .event, .routine].contains(item.kind) else { gesture = nil; return }
            // A press handed over by the start control always moves the block, wherever on the box it began.
            if !fromControl, let top = edge(at: point) { gesture = .resize(id: item.id, start: item.start, end: item.end, top: top) }
            else {
                gesture = .move(id: item.id, grab: geometry.snap(day: hit.day, y: point.y).timeIntervalSince(item.start), start: item.start, end: item.end)
                copying = event.modifierFlags.contains(.option) && item.kind != .routine
                ghost = (hit.frame, item.title)
            }
            return
        }
        select(nil); onDeselect()
        // A click on the activity strip offers to note that stretch: what was done, or the time lost.
        if let entry = activity(at: point) {
            gesture = nil
            NSMenu.popUpContextMenu(activityMenu(entry, at: geometry.instant(day: slot.day, y: point.y)), with: event, for: self); return
        }
        if event.clickCount == 2 {
            gesture = nil
            // Beside an own block, at its hours (its free margin), the new thing is a task in it too.
            if let block = taskBlock(day: slot.day, at: slot.date) { beginTaskDraft(block, at: geometry.snap(day: slot.day, y: point.y, rule: .down)); return }
            beginFreeDraft(day: slot.day, point: point, shift: event.modifierFlags.contains(.shift)); return
        }
        createAllowsOverlap = event.modifierFlags.contains(.shift)
        gesture = .create(day: slot.day, from: geometry.atNow(slot.date), to: slot.date)
    }
    /// A double click on free time (or a finished block's freed hours): an hour's draft from the clicked slot, cut at
    /// the next busy item (a block, a meeting; `freeSpan`) unless ⇧ is held; nothing shorter than a step.
    private func beginFreeDraft(day: Int, point: NSPoint, shift: Bool) {
        let start = freeStart(day: day, geometry.atNow(geometry.snap(day: day, y: point.y, rule: .down), floor: true))
        let end = min(geometry.dayEnd(day), start.addingTimeInterval(3600))
        let span = shift ? (start: start, end: end) : freeSpan(day: day, from: start, to: end)
        if span.end.timeIntervalSince(span.start) >= TimeInterval(PlannerGeometry.snapMinutes * 60) { beginDraft(span.start, span.end) }
    }
    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil); moved = true
        if !began, let gesture {
            began = true; onGestureBegan()
            if case let .move(id, _, _, _) = gesture { showGrip(id) } else if case let .resize(id, _, _, _) = gesture { showGrip(id) }
            // A press on a finished block's freed hours that turns into a drag draws a new block: the block lets go.
            if case .create = gesture, pressedID != nil { pressedID = nil; select(nil); onDeselect() }
        }
        switch gesture {
        case let .create(day, from, _)?:
            let to = geometry.snap(day: day, y: point.y)
            // ⇧ pressed at any point of the drag allows a deliberate overlap (it stays for the rest of this drag).
            let overlap = !createAllowsOverlap && event.modifierFlags.contains(.shift)
            if overlap { createAllowsOverlap = true }
            if to != gestureEnd || overlap { gesture = .create(day: day, from: from, to: to); syncBlockDrafts(); needsDisplay = true; overlay.needsDisplay = true }
        case let .move(id, grab, start, end)?:
            guard let slot = geometry.time(at: point) else { return }
            let duration = end.timeIntervalSince(start)
            var newStart = geometry.atNow(slot.date.addingTimeInterval(-grab))
            newStart = max(geometry.days[slot.day], min(newStart, geometry.dayEnd(slot.day).addingTimeInterval(-duration)))
            guard newStart != start else { return }
            gesture = .move(id: id, grab: grab, start: newStart, end: newStart.addingTimeInterval(duration)); relayout()
        case let .resize(id, start, end, top)?:
            guard let day = geometry.dayIndex(start) else { return }
            let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
            // The moving edge stays on the 15-min grid, at least one step from the other (which keeps its minutes).
            let base = geometry.days[day]
            func grid(_ date: Date, _ rule: FloatingPointRoundingRule) -> Date {
                base.addingTimeInterval((date.timeIntervalSince(base) / step).rounded(rule) * step)
            }
            if top {
                let latest = grid(end.addingTimeInterval(-step), .down)
                let newStart = max(base, min(latest, geometry.atNow(geometry.snap(day: day, y: point.y))))
                guard newStart != start else { return }
                gesture = .resize(id: id, start: newStart, end: end, top: true)
            } else {
                let earliest = grid(start.addingTimeInterval(step), .up)
                let newEnd = min(geometry.dayEnd(day), max(earliest, geometry.snap(day: day, y: point.y)))
                guard newEnd != end else { return }
                gesture = .resize(id: id, start: start, end: newEnd, top: false)
            }
            relayout()
        case nil: break
        }
    }
    private var gestureEnd: Date? { if case let .create(_, _, to)? = gesture { return to }; return nil }
    override func mouseUp(with event: NSEvent) {
        let finished = gesture, copy = copying; gesture = nil; ghost = nil; copying = false
        defer { relayout() }
        if !moved, let id = pressedID { select(id); onOpen(id); return }
        guard moved, let finished else { return }
        switch finished {
        case let .create(day, from, to):
            let span = createSpan(day: day, from: from, to: to)
            guard span.end.timeIntervalSince(span.start) >= TimeInterval(PlannerGeometry.snapMinutes * 60) else { break }
            if let block = span.block { beginTaskDraft(block, span.start, span.end) } else { beginDraft(span.start, span.end) }
        case let .move(id, _, start, end), let .resize(id, start, end, _):
            // The pointer let go: the grip goes, whether or not the block changed (it stays selected when it did).
            showGrip(nil)
            guard let index = state.items.firstIndex(where: { $0.id == id }), state.items[index].start != start || state.items[index].end != end else { return }
            select(id, grip: false)
            if copy { onCopyMove(id, start, end); return }
            // The view shows the change at once; the caller confirms or replaces it with the next state.
            state.items[index].start = start; state.items[index].end = end
            relayout(); window?.displayIfNeeded(); CATransaction.flush()
            onChangeBlock(id, start, end)
        }
    }
    /// esc while dragging puts the block back; otherwise it closes the draft or clears the selection.
    func cancel() {
        if gesture != nil { gesture = nil; ghost = nil; moved = false; showGrip(nil); relayout(); return }
        if draft != nil { endDraft(); return }
        select(nil); onDeselect()
    }

    // MARK: shortcuts and context menu (BloqueGestos 2, 4, 5)
    var selectedItem: PlannerItem? { selectedID.flatMap { id in state.items.first { $0.id == id } } }
    /// The next block of today that can still start (none while one runs).
    var nextID: String? {
        guard !state.items.contains(where: { $0.kind == .block && $0.active }) else { return nil }
        return state.items.filter { $0.kind == .block && !$0.done && !$0.finished && $0.end > state.now
            && state.calendar.isDate($0.start, inSameDayAs: state.now) }.min { $0.start < $1.start }?.id
    }
    /// ⌫ ↵ esc ⌥↑ ⌥↓ c and ⌘E ⌘D ⌘C ⌘V. True when handled.
    func handleKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if draft != nil, flags == .command, event.keyCode == 36 || event.keyCode == 76 { commitDraft(more: true); return true }
        // ⌥↑ ⌥↓ resize the draft; ⇧⌥↓ lets it run over the next busy item on purpose (as ⇧ while dragging).
        if draft != nil, flags == .option || flags == [.option, .shift], event.keyCode == 126 || event.keyCode == 125 {
            adjustDraftDuration(step: event.keyCode == 125 ? 1 : -1, overlap: flags.contains(.shift)); return true
        }
        if draft != nil, event.keyCode != 53 { return false }
        if event.keyCode == 53 { if gesture != nil || draft != nil || selectedID != nil { cancel(); return true }; return false }
        if flags == [], (event.charactersIgnoringModifiers ?? "").lowercased() == "c" {
            onQuickCreate(); return true
        }
        if flags == .command, event.charactersIgnoringModifiers == "v" {
            guard canPaste(), let time = pointerTime ?? selectedItem?.end else { return false }
            onPaste(time); return true
        }
        // ↑ ↓ walk the blocks and routines by time (keyboard reach to every box); the first ↓ picks what comes next.
        if flags == [], event.keyCode == 125 || event.keyCode == 126 {
            let boxes: [PlannerItem] = placements.map(\.item).filter { [.block, .routine, .event].contains($0.kind) }
            let ordered = boxes.sorted { a, b in a.start != b.start ? a.start < b.start : a.id < b.id }
            guard !ordered.isEmpty else { return false }
            let step = event.keyCode == 125 ? 1 : -1
            let target: PlannerItem
            if let current = ordered.firstIndex(where: { $0.id == selectedID }) {
                target = ordered[max(0, min(ordered.count - 1, current + step))]
            } else { target = ordered.first { $0.end > state.now } ?? ordered[ordered.count - 1] }
            select(target.id, grip: false)
            if let view = itemViews[target.id] { scrollToVisible(view.frame.insetBy(dx: 0, dy: -24)) }
            NSAccessibility.post(element: itemViews[target.id] as Any, notification: .focusedUIElementChanged)
            return true
        }
        guard let item = selectedItem else { return false }
        // The event's own fields change by key only where the menu offers them (`fieldsEditable`, the card's
        // `editable`): a worked or running block, a stale or foreign event take no ⌫, ⌘E, ⌘D or ⌥↑/⌥↓.
        let editable = fieldsChange(item)
        switch (flags, event.keyCode, event.charactersIgnoringModifiers ?? "") {
        // Never while the block's card is open (`detailOpen`): there ⌫ belongs to the card's rows.
        case ([], 51, _), ([], 117, _): guard editable, !detailOpen() else { return false }; onDelete(item.id)
        // ↵ opens the selected block's card, as a click (Abrir ↵); starting it is ▶, its action or «Empezar ahora».
        case ([], 36, _), ([], 76, _): onOpenFocused(item.id)
        case (.command, _, "e"): guard editable else { return false }; onEdit(item.id)
        case (.command, _, "d"): guard editable else { return false }; onDuplicate(item.id)
        case (.command, _, "c"): onCopy(item.id)
        case (.option, 126, _), (.option, 125, _):
            guard editable, item.kind != .routine else { return false }
            let step = TimeInterval(PlannerGeometry.snapMinutes * 60) * (event.keyCode == 125 ? 1 : -1)
            let end = max(item.start.addingTimeInterval(TimeInterval(PlannerGeometry.snapMinutes * 60)), item.end.addingTimeInterval(step))
            guard end != item.end, let index = state.items.firstIndex(where: { $0.id == item.id }) else { return true }
            state.items[index].end = end; relayout(); onChangeBlock(item.id, item.start, end)
        default: return false
        }
        return true
    }
    override func keyDown(with event: NSEvent) { if !handleKey(event) { super.keyDown(with: event) } }
    /// The one rule for Editar, Duplicar, Color, Eliminar and resizing by key, in the menu and the shortcuts alike: an
    /// own item whose card lets its event fields change (`fieldsEditable`, i.e. `detail(id)?.editable ?? item.editable`).
    func fieldsChange(_ item: PlannerItem) -> Bool { item.editable && fieldsEditable(item.id) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        pointerTime = geometry.time(at: point)?.date
        let item = placement(at: point)?.item
        if let item, item.kind == .block || item.kind == .event { select(item.id) } else { select(nil) }
        if item == nil, let entry = activity(at: point), let slot = geometry.time(at: point) {
            return activityMenu(entry, at: geometry.instant(day: slot.day, y: point.y))
        }
        return contextMenu(for: item.flatMap { $0.kind == .block || $0.kind == .event ? $0 : nil })
    }
    /// Abrir, Editar, Duplicar, Copiar, Pegar · Empezar ahora, Color · Eliminar; on free time Pegar (and, on past free
    /// time, «Apuntar trabajo aquí…»).
    func contextMenu(for item: PlannerItem?) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        func add(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, enabled: Bool = true, _ run: @escaping () -> Void) {
            let entry = PlannerMenuItem(title, key: key, modifiers: modifiers, run: run); entry.isEnabled = enabled; menu.addItem(entry)
        }
        let time = pointerTime
        guard let item else {
            add("Pegar", "v", enabled: canPaste() && time != nil) { [weak self] in if let time { self?.onPaste(time) } }
            // Past free time can be noted as work: «Apuntar trabajo aquí…» (time lost is no longer noted here).
            if let time, let work = workRange(at: time) {
                menu.addItem(.separator())
                add("Apuntar trabajo aquí…", "", []) { [weak self] in self?.beginDraft(work.start, work.end, log: .work) }
            }
            return menu
        }
        // The event's own fields (Editar, Duplicar, Color, Eliminar) only where the caller lets them change: a foreign
        // event, a stale one or a worked block (its card is read-only, `fieldsEditable`) leaves them out of the menu.
        let id = item.id, editable = fieldsChange(item)
        add("Abrir", "\r", []) { [weak self] in self?.onOpen(id) }
        if editable {
            add("Editar", "e") { [weak self] in self?.onEdit(id) }
            add("Duplicar", "d") { [weak self] in self?.onDuplicate(id) }
        }
        add("Copiar", "c") { [weak self] in self?.onCopy(id) }
        add("Pegar", "v", enabled: canPaste() && time != nil) { [weak self] in if let time { self?.onPaste(time) } }
        menu.addItem(.separator())
        if item.kind == .block {
            if item.active { add(PlannerStartButton.finishLabel) { [weak self] in self?.onFinish(id) } }
            else if item.finished { add(PlannerStartButton.resumeLabel, enabled: item.resumable) { [weak self] in self?.onResume(id) } }
            else { add("Empezar ahora", enabled: !item.done) { [weak self] in self?.onStart(id) } }
        }
        guard editable else {
            if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.numberOfItems - 1) }
            return menu
        }
        let colors = NSMenu()
        for (colorID, name, color) in [("", "Color del calendario", palette.event)] + Theme.googleColors.map({ ($0.id, $0.name, $0.color) }) {
            let entry = PlannerMenuItem(name, key: "", modifiers: [], run: { [weak self] in self?.onColor(id, colorID) })
            entry.image = PlannerMenuItem.swatch(color, dashed: colorID.isEmpty)
            colors.addItem(entry)
        }
        let color = NSMenuItem(title: "Color", action: nil, keyEquivalent: ""); color.submenu = colors
        menu.addItem(color)
        menu.addItem(.separator())
        add("Eliminar", String(UnicodeScalar(NSBackspaceCharacter)!), []) { [weak self] in self?.onDelete(id) }
        return menu
    }

    // MARK: drop a task
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let id = PlannerPasteboard.taskID(from: sender.draggingPasteboard) else { clearDrop(); return [] }
        showDrop(at: convert(sender.draggingLocation, from: nil), taskID: id)
        return dropTime == nil ? [] : .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { clearDrop() }
    override func draggingEnded(_ sender: NSDraggingInfo) { clearDrop() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptDrop(sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil))
    }
    /// Where a task dropped at `point` goes, for the preview and the drop alike: into an own block under it, or a new
    /// block at the slot's time. A finished block's freed hours (after its session, `PlannerItem.freedFrom`) are free
    /// time: the drop there is a new block, starting no earlier than the session's end.
    func dropTarget(at point: NSPoint) -> (date: Date, block: String?)? {
        guard let slot = geometry.dropTime(at: point) else { return nil }
        let instant = geometry.instant(day: slot.day, y: point.y)
        let hit = placements.last { $0.item.kind == .block && $0.item.editable && $0.frame.contains(point) }
        if let hit, let freed = hit.item.freedFrom, instant >= freed { return (freeStart(day: slot.day, slot.date), nil) }
        return (slot.date, hit?.item.id)
    }
    private func clearDrop() {
        guard dropTime != nil else { return }
        dropTime = nil; dropKey = nil; dropPreview = nil; overlay.needsDisplay = true
    }
    func showDrop(at point: NSPoint, taskID: String = "") {
        guard let target = dropTarget(at: point) else { clearDrop(); return }
        let date = target.date, block = target.block
        if let key = dropKey, key.id == taskID, key.date == date, key.block == block { return }
        dropKey = (taskID, date, block)
        dropTime = date
        dropPreview = previewDrop?(taskID, date, block)
        overlay.needsDisplay = true
    }
    @discardableResult func acceptDrop(_ pasteboard: NSPasteboard, at point: NSPoint) -> Bool {
        clearDrop()
        guard let id = PlannerPasteboard.taskID(from: pasteboard), let target = dropTarget(at: point) else { return false }
        // On an own block the task joins it (several tasks in one block); elsewhere it gets a block of its own.
        if let block = target.block {
            onDropTaskInBlock(id, block); return true
        }
        onDropTask(id, target.date); return true
    }

    // MARK: drawing
    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill(); bounds.fill()
        let top = geometry.y(hour: Double(geometry.firstHour)), bottom = geometry.y(hour: Double(geometry.lastHour))
        let today = state.calendar.startOfDay(for: state.now)
        for (index, day) in geometry.days.enumerated() {
            let x = geometry.columnX(index), width = geometry.columnWidth
            if day == today { palette.today.setFill(); NSRect(x: x + 1, y: top, width: width - 1, height: bottom - top).fill() }
            let line = palette.line
            (Theme.systemIncreasesContrast ? line : line.withAlphaComponent(line.alphaComponent * 0.72)).setFill()
            for hour in geometry.firstHour...geometry.lastHour { NSRect(x: x + 1, y: geometry.y(hour: Double(hour)), width: width - 1, height: 1).fill() }
            palette.separator.setFill(); NSRect(x: x, y: top, width: 1, height: bottom - top).fill()
        }
        let labels: [NSAttributedString.Key: Any] = [.font: PlannerText.labelFont, .foregroundColor: palette.muted]
        for label in hourLabels { ("\(label.hour):00" as NSString).draw(at: label.rect.origin, withAttributes: labels) }
        drawActivity(dirtyRect)
        // Shadows outside the hovered and the active boxes (CSS box-shadow never paints under its box).
        // Only the hovered box lifts: the active one is told by its outline, with no glow.
        for placement in placements where placement.item.kind != .session && placement.item.id == hoveredID {
            let radius: CGFloat = placement.item.kind == .routine ? 14 : 12
            NSGraphicsContext.saveGraphicsState()
            let outside = NSBezierPath(rect: bounds); outside.append(NSBezierPath(continuousRect: placement.frame, radius: radius))
            outside.windingRule = .evenOdd; outside.addClip()
            let shadow = NSShadow(); shadow.shadowOffset = NSSize(width: 0, height: -2); shadow.shadowBlurRadius = 8
            shadow.shadowColor = palette.shadow.withAlphaComponent(0.08); shadow.set()
            palette.background.setFill(); NSBezierPath(continuousRect: placement.frame, radius: radius).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        // What really happened, under the boxes.
        for placement in placements {
            let color = placement.item.kind == .routine ? palette.routineDone : palette.fill(placement.item.depth)
            for rect in placement.fills where rect.intersects(dirtyRect) { color.setFill(); NSBezierPath(continuousRect: rect, radius: 11).fill() }
            // Distraction is only its red marks on the box's left edge (the overlay) and the card's red line: no ground.
            // A pause is a gap in the fill, named where it has room below the block's title.
            for pause in placement.pauses where placement.item.parts.isEmpty && pause.rect.intersects(dirtyRect) && pause.rect.height >= PlannerText.subLine
                && pause.rect.minY >= placement.frame.minY + 36 {
                PlannerText.draw(PlannerText.ellipsized("Pausa" + PlannerText.separator + PlannerText.duration(pause.minutes), width: pause.rect.width - 16,
                                                        font: PlannerText.subFont),
                                 x: pause.rect.minX + 8, top: pause.rect.midY - PlannerText.subLine / 2, height: PlannerText.subLine,
                                 font: PlannerText.subFont, color: palette.muted)
            }
        }
        // A draft for a task in a block is one of the block's rows (the block draws it).
        if case let .create(day, from, to)? = gesture, case let span = createSpan(day: day, from: from, to: to), span.block == nil {
            drawDraft(day: day, start: span.start, end: span.end)
        }
        if let ghost { drawGhost(ghost.frame, title: ghost.title) }
        if let draft, draftBlock == nil, let day = geometry.dayIndex(draft.start) { drawTitledDraft(draftRect(day: day, draft.start, draft.end)) }
    }

    /// The card and label are on the top layer so a busy slot never hides the drop action.
    func drawDropPreview() {
        guard let preview = dropPreview, let day = geometry.dayIndex(preview.start) else { return }
        let rect = geometry.box(preview.start, preview.end, day: day, x: geometry.columnX(day) + 4,
            width: geometry.columnWidth - 8, minimum: PlannerGeometry.minimumHeight)
        let path = NSBezierPath(continuousRect: rect.insetBy(dx: 1, dy: 1), radius: 7)
        palette.active.withAlphaComponent(0.12).setFill(); path.fill()
        path.lineWidth = 1.5; path.setLineDash([5, 3], count: 2, phase: 0); palette.active.setStroke(); path.stroke()
        let font = PlannerText.subFont
        let label = preview.action + " · " + PlannerText.clock(preview.start, state.calendar) + " – " + PlannerText.clock(preview.end, state.calendar)
        let width = min(bounds.width - 12, ceil(PlannerText.width(label, font)) + 20)
        let box = NSRect(x: max(6, min(bounds.maxX - width - 6, rect.minX)), y: max(visibleRect.minY + 2, min(visibleRect.maxY - 26, rect.minY - 26)), width: width, height: 24)
        palette.foreground.setFill(); NSBezierPath(continuousRect: box, radius: 7).fill()
        PlannerText.draw(PlannerText.ellipsized(label, width: width - 16, font: font), x: box.minX + 8, top: box.minY, height: box.height, font: font, color: palette.onForeground)
    }
    /// The activity strip, two lanes on one time axis. The Mac: each stretch as one quiet card with its main app and its
    /// minutes. The iPhone: a thin rail down its lane with each use as a bead on it: a glance is a 10 pt dot at its
    /// moment, a longer use a pill drawn to scale (16 pt wide once it is that tall), both ringed in the background so the rail breaks around them.
    /// Red only where a distraction app (the list, minus the block's allowed apps) met a deep block or session: the Mac
    /// card's 2 pt edge and the pill's ground at those hours, or the whole dot. Everything else stays neutral; the help
    /// tag lists every app.
    private func drawActivity(_ dirtyRect: NSRect) {
        let rects = geometry.activityRects(state.activity)
        guard !rects.isEmpty else { return }
        for day in geometry.days.indices where geometry.activityWidth(day) > 0 {
            let rail = NSRect(x: geometry.laneX(day, iPhone: true) + PlannerGeometry.phoneLaneWidth / 2 - 0.5, y: bounds.minY, width: 1, height: bounds.height)
            if rail.intersects(dirtyRect) { palette.separator.setFill(); rail.fill() }
        }
        let deep = state.items.filter { $0.depth == .deep }.flatMap(\.distraction)
        let name: [NSAttributedString.Key: Any] = [.font: PlannerText.quietTitleFont, .foregroundColor: palette.foreground]
        let sub: [NSAttributedString.Key: Any] = [.font: PlannerText.subFont, .foregroundColor: palette.muted]
        let warn: [NSAttributedString.Key: Any] = [.font: PlannerText.subFont, .foregroundColor: palette.distraction]
        for (entry, rect) in rects where rect.intersects(dirtyRect) {
            let column = geometry.days.indices.first { geometry.laneX($0, iPhone: entry.iPhone) == rect.minX } ?? 0
            // The stretch's distraction that happened inside deep work, at its exact hours (at least 2 pt to be seen).
            let lost = Self.union(entry.distraction.flatMap { span in deep.compactMap { $0.intersection(with: span) } })
            let bands = lost.map { span -> NSRect in
                let top = min(max(rect.minY, geometry.y(max(span.start, entry.start), day: column)), rect.maxY - 2)
                return NSRect(x: rect.minX, y: top, width: rect.width, height: max(2, min(rect.maxY, geometry.y(min(span.end, entry.end), day: column)) - top))
            }
            if entry.iPhone {
                let glance = rect.height <= PlannerGeometry.phoneMinimum
                // A pill only once it is taller than wide; a short use stays a 10 pt capsule, never a blob.
                let width: CGFloat = rect.height >= 16 ? 16 : PlannerGeometry.phoneMinimum
                let bead = NSRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: rect.height)
                let path = { (r: NSRect) in NSBezierPath(roundedRect: r, xRadius: min(r.width, r.height) / 2, yRadius: min(r.width, r.height) / 2) }
                palette.background.setFill(); path(bead.insetBy(dx: -2, dy: -2)).fill()
                (glance && !lost.isEmpty ? palette.distraction : palette.muted).setFill(); path(bead).fill()
                if !glance, !bands.isEmpty {
                    NSGraphicsContext.saveGraphicsState(); path(bead).addClip()
                    palette.distraction.setFill(); bands.forEach { NSRect(x: bead.minX, y: $0.minY, width: bead.width, height: $0.height).fill() }
                    NSGraphicsContext.restoreGraphicsState()
                }
                continue
            }
            let radius = min(6, rect.height / 2)
            palette.activityWork.setFill(); NSBezierPath(continuousRect: rect, radius: radius).fill()
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(continuousRect: rect, radius: radius).addClip()
            palette.distraction.setFill(); bands.forEach { NSRect(x: rect.minX, y: $0.minY, width: 2, height: $0.height).fill() }
            NSGraphicsContext.restoreGraphicsState()
            guard rect.height >= 17, let main = entry.apps.first else { continue }
            let inner = NSRect(x: rect.minX + 8, y: rect.minY + 2, width: rect.width - 12, height: rect.height - 4)
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: inner).addClip()
            // The main app, and its stretch's minutes beside it (below it when the bar is tall enough).
            let title = NSMutableAttributedString(string: main.name, attributes: name)
            let minutes = PlannerText.duration(entry.minutes)
            if rect.height >= 34 {
                (minutes as NSString).draw(at: NSPoint(x: inner.minX, y: inner.minY + PlannerText.titleLine), withAttributes: sub)
            } else {
                // Beside the name only when both fit; a slim strip keeps the name and leaves the minutes to the help tag.
                let both = NSAttributedString(string: "  " + minutes, attributes: sub)
                if title.size().width + both.size().width <= inner.width { title.append(both) }
            }
            // A name too long for the strip ends in «…» instead of being cut mid-letter.
            let tail = NSMutableParagraphStyle(); tail.lineBreakMode = .byTruncatingTail
            title.addAttribute(.paragraphStyle, value: tail, range: NSRange(location: 0, length: title.length))
            title.draw(with: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: PlannerText.titleLine), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            if rect.height >= 51, !lost.isEmpty {
                // Only the distraction that met deep work: its minutes, red like its edge.
                let total = "⚠ " + PlannerText.duration(Int((lost.reduce(0) { $0 + $1.duration } / 60).rounded()))
                (total as NSString).draw(at: NSPoint(x: inner.minX, y: inner.minY + PlannerText.titleLine * 2), withAttributes: warn)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    /// The spans as one sorted set: overlaps and touching pieces merged, empty ones dropped.
    static func union(_ spans: [DateInterval]) -> [DateInterval] {
        var merged: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) where span.duration > 0 {
            if let last = merged.last, span.start <= last.end { merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end)) }
            else { merged.append(span) }
        }
        return merged
    }
    private func drawDraft(day: Int, start: Date, end: Date) {
        let rect = geometry.box(start, end, day: day, x: geometry.columnX(day) + 5, width: geometry.columnWidth - 9, minimum: PlannerGeometry.minimumHeight)
        let path = NSBezierPath(continuousRect: rect.insetBy(dx: 0.75, dy: 0.75), radius: 7.25); path.lineWidth = 1.5
        palette.hover.setFill(); path.fill(); path.setLineDash([4.5, 3], count: 2, phase: 0); palette.dashed.setStroke(); path.stroke()
        let text = PlannerText.clock(start, state.calendar) + " – " + PlannerText.clock(end, state.calendar)
        (text as NSString).draw(at: NSPoint(x: rect.minX + 9, y: rect.minY + 4), withAttributes: [.font: PlannerText.subFont, .foregroundColor: palette.foreground])
    }
}
