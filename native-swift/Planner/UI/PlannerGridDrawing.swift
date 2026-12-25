import AppKit

/// What the grid paints around and under its boxes, and over them (deadlines, now, the drop).
extension PlannerGrid {
    /// While something is being placed, every hour shows with its line; at rest, the day is quiet (every other hour).
    var placing: Bool { began && gesture != nil || draft != nil || composing != nil || dropTime != nil }

    /// Every mark under and over the boxes, each at its own place. What has the same `key` as before keeps its picture.
    func layoutMarks() {
        ground.frame = bounds; overlay.frame = bounds
        ground.showToday(todayColumn, color: palette.today)
        ground.show(groundMarks); overlay.show(overlayMarks)
        let lined = placing || Theme.systemIncreasesContrast
        ground.showLines(lined ? geometry.days.indices.flatMap { index -> [NSRect] in
            let span = geometry.itemSpan(index)
            return (geometry.firstHour...geometry.lastHour).map { NSRect(x: span.x, y: geometry.y(hour: Double($0)), width: span.width, height: 1) }
        } + dayLines : weekLines + dayLines, color: lined ? palette.line : palette.line.withAlphaComponent(0.6))
    }
    /// Seven days share one column of hours: a line at each of them takes the eye across, under the boxes.
    var weekLines: [NSRect] {
        guard state.mode == .week else { return [] }
        return (geometry.firstHour..<geometry.lastHour).filter { $0 % 2 == 0 }.map { NSRect(x: geometry.columnX(0), y: geometry.y(hour: Double($0)), width: geometry.right - geometry.columnX(0), height: 1) }
    }
    /// And one between each two days: with few blocks the columns had no edges.
    var dayLines: [NSRect] {
        guard state.mode == .week else { return [] }
        return (1..<geometry.days.count).map { NSRect(x: (geometry.columnX($0) - geometry.gap / 2).rounded(), y: 0, width: 1, height: bounds.height) }
    }
    /// Today's column, a little lighter than the rest of the week.
    var todayColumn: NSRect? {
        guard state.mode == .week, let index = geometry.dayIndex(state.now) else { return nil }
        let left = (geometry.columnX(index) - geometry.gap / 2).rounded() + (index == 0 ? 0 : 1)
        return NSRect(x: left, y: 0, width: (geometry.columnX(index + 1) - geometry.gap / 2).rounded() - left, height: bounds.height)
    }
    private var groundMarks: [PlannerMark] {
        var marks: [PlannerMark] = []
        let labels: [NSAttributedString.Key: Any] = [.font: PlannerText.labelFont, .foregroundColor: palette.muted]
        for label in hourLabels {
            marks.append(PlannerMark(label.rect, key: "\(label.hour)") { ("\(label.hour):00" as NSString).draw(at: label.rect.origin, withAttributes: labels) })
        }
        if let rect = gapMark { marks.append(PlannerMark(rect) { [unowned self] in drawGaps() }) }
        for placement in placements {
            // Work that ran past the block's outline (or began before it), whole and under the box: its rounded corners show the
            // same sky, never a step.
            for rect in placement.fills where rect.minY < placement.frame.minY - 1 || rect.maxY > placement.frame.maxY + 1 {
                let from = geometry.hour(y: rect.minY), to = geometry.hour(y: rect.maxY)
                marks.append(PlannerMark(rect, key: "\(from) \(to)") { PlannerPalette.fillSky(NSBezierPath(continuousRect: rect, radius: 9), in: rect, from: from, to: to, strength: placement.item.active ? 1 : PlannerPalette.behind) })
            }
        }
        // A draft for a task in a block is one of the block's rows (the block draws it).
        if case let .create(day, from, to)? = gesture, moved, case let span = createSpan(day: day, from: from, to: to), span.block == nil, span.end > span.start {
            let rect = draftRect(day: day, span.start, span.end)
            marks.append(PlannerMark(rect) { [unowned self] in
                drawSkyOutline(rect, from: span.start)
                PlannerText.draw(draftHours((span.start, span.end)), x: rect.minX + 16, top: rect.height < 36 ? rect.minY : rect.minY + 8, height: rect.height < 36 ? rect.height : PlannerText.titleLine,
                                 font: PlannerText.narrowFont, color: palette.foreground)
            })
        }
        if let ghost, moved { marks.append(PlannerMark(ghost.frame, key: ghost.title) { [unowned self] in drawGhost(ghost.frame, title: ghost.title) }) }
        if let draft, draftBlock == nil, let day = geometry.dayIndex(draft.start) {
            let rect = draftRect(day: day, draft.start, draft.end)
            marks.append(PlannerMark(rect) { [unowned self] in drawTitledDraft(rect) })
        } else if let rect = composeRect() {
            marks.append(PlannerMark(rect) { [unowned self] in drawComposingDraft(rect) })
        }
        return marks
    }
    private var overlayMarks: [PlannerMark] {
        var marks = deadlineMarks()
        if let line = nowLine { marks.append(PlannerMark(line, key: "now") { [palette] in palette.now.setFill(); NSBezierPath(roundedRect: line, xRadius: 0.75, yRadius: 0.75).fill() }) }
        if let label = nowLabel {
            // The brightest thing of the column: now is found before anything else.
            let room = geometry.gutter - 2 - (geometry.days.count == 7 ? 2 : 8), wide = min(room, label.rect.width + 14)
            let pill = NSRect(x: max(1, min(label.rect.maxX + 7, room + 1) - wide), y: label.rect.minY - 3, width: wide, height: label.rect.height + 6)
            marks.append(PlannerMark(pill, key: label.text) { [palette, nowFont] in
                palette.now.setFill(); NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
                (label.text as NSString).draw(at: NSPoint(x: pill.midX - label.rect.width / 2, y: label.rect.minY), withAttributes: [.font: nowFont, .foregroundColor: palette.onForeground])
            })
        }
        if let drop = dropMark { marks.append(drop) }
        return marks
    }
    /// The hour labels drawn (24:00 has none): each with its rect, without the one the now label covers.
    private static let hourSizes = (0...24).map { ("\($0):00" as NSString).size(withAttributes: [.font: PlannerText.labelFont]) }
    var hourLabels: [(hour: Int, rect: NSRect)] {
        let now = nowLabel?.rect.insetBy(dx: 0, dy: -4)
        return (geometry.firstHour..<geometry.lastHour).filter { placing || $0 % 2 == 0 || geometry.hourHeight >= 72 }.compactMap { hour in
            let size = Self.hourSizes[hour]
            let rect = NSRect(x: geometry.labelRight - size.width, y: geometry.y(hour: Double(hour)) - size.height / 2, width: size.width, height: size.height)
            return now.map { rect.intersects($0) } == true ? nil : (hour, rect)
        }
    }
    /// A slot lit with the sky of its hours: where a task lands, or the question of a free gap.
    func drawSky(_ rect: NSRect, from start: Date) {
        let radius: CGFloat = rect.height < 30 ? 9 : 12
        PlannerPalette.fillSky(NSBezierPath(continuousRect: rect, radius: radius), in: rect, from: geometry.hour(y: rect.minY), to: geometry.hour(y: rect.maxY))
    }
    func drawSkyOutline(_ rect: NSRect, from start: Date) {
        let radius: CGFloat = rect.height < 30 ? 9 : 14
        palette.background.setFill(); NSBezierPath(continuousRect: rect, radius: radius).fill()
        let ring = NSBezierPath(continuousRect: rect, radius: radius); ring.append(NSBezierPath(continuousRect: rect.insetBy(dx: 2, dy: 2), radius: radius - 2)); ring.windingRule = .evenOdd
        PlannerPalette.fillSky(ring, in: rect, from: geometry.hour(y: rect.minY), to: geometry.hour(y: rect.maxY))
    }
    /// The block's old place while it moves: a dashed outline and its title at low contrast.
    private func drawGhost(_ frame: NSRect, title: String) {
        let path = NSBezierPath(continuousRect: frame.insetBy(dx: 0.5, dy: 0.5), radius: 13.5)
        palette.background.setFill(); path.fill(); path.setLineDash([4.5, 3], count: 2, phase: 0); palette.unmeasured.setStroke(); path.stroke()
        let line = PlannerText.ellipsized(title, width: frame.width - 32, font: PlannerText.narrowFont)
        PlannerText.draw(line, x: frame.minX + 16, top: frame.minY, height: min(frame.height, 36), font: PlannerText.narrowFont, color: palette.muted.withAlphaComponent(0.6))
    }

    // MARK: now

    private static let nowFonts = [14, 12].map { NSFont.monospacedDigitSystemFont(ofSize: $0, weight: .bold) }
    /// Smaller where the hours have less room (the week, three days in a narrow window): at 14 it touched the window's edge.
    var nowFont: NSFont { Self.nowFonts[geometry.labelRight < 46 ? 1 : 0] }
    /// The now line across today's column. Inside a box there is none: the block's own level (or its place) tells the hour.
    var nowLine: NSRect? {
        guard let day = geometry.dayIndex(state.now), !placements.contains(where: { $0.day == day && $0.item.kind != .session && $0.item.start <= state.now && state.now < $0.item.occupiedEnd }) else { return nil }
        let span = geometry.itemSpan(day)
        // It reaches towards its hour in the margin, never under it.
        let lead = day == 0 ? min(12, max(0, geometry.gutter - geometry.labelRight - 5)) : 0
        return NSRect(x: span.x - lead, y: geometry.y(state.now, day: day) - 0.75, width: span.width + lead, height: 1.5)
    }
    /// «11:42» in the hours' room, level with now; the hour label it would touch gives way to it.
    var nowLabel: (text: String, rect: NSRect)? {
        guard let day = geometry.dayIndex(state.now) else { return nil }
        let text = PlannerText.clock(state.now, state.calendar), width = PlannerText.width(text, nowFont), height = ceil(nowFont.ascender - nowFont.descender)
        return (text, NSRect(x: geometry.labelRight - width, y: (geometry.y(state.now, day: day) - height / 2).rounded(), width: width, height: height))
    }
}

extension PlannerGrid {
    /// Each deadline: an ink line across its day at its hour with «Entrega · título» over it and the hour at its right. It
    /// is a mark, never a block: it takes no room from the items, and over a box only its line shows.
    func deadlineMarks() -> [PlannerMark] {
        let bold = PlannerText.narrowFont, plain = PlannerText.subFont, ink = palette.foreground
        var taken: [NSRect] = [], marks: [PlannerMark] = []
        for deadline in state.deadlines {
            guard let day = geometry.dayIndex(deadline.at) else { continue }
            let y = min(geometry.y(deadline.at, day: day), geometry.y(hour: Double(geometry.lastHour)) - 1), span = geometry.itemSpan(day)
            let boxes = placements.filter { $0.day == day }.map(\.frame) + taken
            let line = NSRect(x: span.x, y: y - 1.5, width: span.width, height: 1.5)
            marks.append(PlannerMark(line, key: "deadline") { ink.setFill(); line.fill() })
            guard let row = [y - 22, y + 3, y - 42].map({ NSRect(x: span.x, y: $0, width: span.width, height: 17) }).first(where: { row in bounds.contains(row) && !boxes.contains { $0.intersects(row) } }) else { continue }
            taken.append(row)
            let hour = PlannerText.clock(deadline.at, geometry.calendar), wide = span.width >= 200, inset: CGFloat = wide ? 14 : 2
            let named = deadline.title.localizedLowercase.hasPrefix("entrega ") || !wide, name = (wide ? "" : "⚑ ") + (named ? deadline.title : "Entrega · " + deadline.title)
            let room = row.width - 2 * inset - (wide ? PlannerText.width(hour, plain) + 12 : 0)
            marks.append(PlannerMark(row, key: name + hour) {
                PlannerText.draw(PlannerText.compactTitle(name, width: room, font: bold), x: row.minX + inset, top: row.minY, height: 17, font: bold, color: ink)
                if wide { PlannerText.draw(hour, x: row.maxX - inset - PlannerText.width(hour, plain), top: row.minY, height: 17, font: plain, color: ink) }
            })
        }
        return marks
    }
    /// The slot where the dragged task lands, lit with its hours' sky: its hours, or the block it joins.
    var dropMark: PlannerMark? {
        guard let preview = dropPreview, let day = geometry.dayIndex(preview.start) else { return nil }
        let span = geometry.itemSpan(day), calendar = state.calendar
        let rect = geometry.box(preview.start, preview.end, day: day, x: span.x, width: span.width, minimum: PlannerGeometry.minimumHeight)
        let hours = PlannerText.clock(preview.start, calendar) + " – " + PlannerText.clock(preview.end, calendar)
        let text = preview.action.isEmpty ? hours : hours + PlannerText.separator + preview.action, low = rect.height < 36, font = span.width < 200 ? PlannerText.narrowFont : PlannerText.titleFont
        return PlannerMark(rect, key: text) { [unowned self] in
            drawSky(rect, from: preview.start)
            PlannerText.draw(PlannerText.ellipsized(text, width: rect.width - 28, font: font), x: rect.minX + 14, top: low ? rect.minY : rect.minY + 8,
                             height: low ? rect.height : PlannerText.titleLine, font: font, color: PlannerPalette.ink(on: geometry.hour(y: rect.minY + 14)))
        }
    }
}

/// One thing the grid paints, in the grid's coordinates. nil `key`: painted again every time.
struct PlannerMark {
    var rect: NSRect, key: String?, paint: () -> Void
    init(_ rect: NSRect, key: String? = nil, paint: @escaping () -> Void) { self.rect = rect; self.key = key; self.paint = paint }
}

/// The marks under or over the boxes, each a small view at its own place. The day is 24 hours tall and as wide as the
/// window: painted in one piece, its two layers alone took 23 MB for a few words and a line. They never take the mouse.
final class PlannerMarks: NSView {
    private final class Spot: NSView {
        var mark: PlannerMark
        init(_ mark: PlannerMark) { self.mark = mark; super.init(frame: mark.rect) }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.translateBy(x: -frame.minX, y: -frame.minY); mark.paint()
        }
    }
    private var spots: [Spot] = []
    private var lines: CAShapeLayer?, today: CALayer?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    func show(_ marks: [PlannerMark]) {
        while spots.count > marks.count { spots.removeLast().removeFromSuperview() }
        for (index, mark) in marks.enumerated() {
            // Whole points outside, so a mark at half a point is not blurred into its edge.
            let frame = mark.rect.insetBy(dx: -1, dy: -1).integral
            guard index < spots.count else {
                let spot = Spot(mark); spot.frame = frame; spots.append(spot); addSubview(spot); continue
            }
            let spot = spots[index], same = mark.key != nil && mark.key == spot.mark.key && mark.rect.size == spot.mark.rect.size
                && mark.rect.minY - frame.minY == spot.mark.rect.minY - spot.frame.minY && mark.rect.minX - frame.minX == spot.mark.rect.minX - spot.frame.minX
            spot.mark = mark
            if spot.frame != frame { spot.frame = frame }
            if !same { spot.needsDisplay = true }
        }
    }
    /// A colour the screen fills, no picture of it.
    func showToday(_ rect: NSRect?, color: NSColor) {
        guard let rect else { today?.removeFromSuperlayer(); today = nil; return }
        wantsLayer = true
        let shape = today ?? CALayer()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.frame = rect; shape.backgroundColor = Theme.cgColor(color, for: effectiveAppearance); shape.zPosition = -2
        if today == nil { layer?.addSublayer(shape); today = shape }
        CATransaction.commit()
    }
    /// The hour lines while something is being placed: shapes the screen draws, no picture of them.
    func showLines(_ rects: [NSRect], color: NSColor) {
        guard !rects.isEmpty else { lines?.removeFromSuperlayer(); lines = nil; return }
        wantsLayer = true
        let shape = lines ?? CAShapeLayer(), path = CGMutablePath()
        rects.forEach { path.addRect($0) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.path = path; shape.fillColor = Theme.cgColor(color, for: effectiveAppearance); shape.zPosition = -1
        if lines == nil { layer?.addSublayer(shape); lines = shape }
        CATransaction.commit()
    }
}
