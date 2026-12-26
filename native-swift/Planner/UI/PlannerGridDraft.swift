import AppKit

/// BloqueGestos 3: the new block takes its title in place («↵ crear · ⌘↵ más opciones · esc cancelar»), and
/// BloqueGestos 1: the dashed ghost where a moving block was.
extension PlannerGrid: NSTextFieldDelegate {
    func setUpDraft() {
        draftField.isBordered = false; draftField.drawsBackground = false; draftField.focusRingType = .none
        draftField.font = PlannerText.titleFont; draftField.textColor = palette.foreground
        draftField.placeholderString = "Título"; draftField.delegate = self; draftField.isHidden = true
        draftField.cell?.isScrollable = true; draftField.cell?.wraps = false
        draftField.setAccessibilityLabel("Título del bloque nuevo")
        draftHint.isHidden = true
        addSubview(draftField); addSubview(draftHint)
    }
    func draftRect(day: Int, _ start: Date, _ end: Date) -> NSRect {
        if let view = draftBlock.flatMap({ itemViews[$0] }), let row = view.draftRow { return view.convert(row, to: self) }
        let span = geometry.itemSpan(day)
        return geometry.box(start, end, day: day, x: span.x, width: span.width, minimum: PlannerGeometry.minimumHeight)
    }
    func composeRect() -> NSRect? {
        guard let comp = composing, let day = geometry.dayIndex(comp.start) else { return nil }
        let end: Date
        if case let .resizeCompose(_, draggedEnd, _)? = gesture { end = draggedEnd } else { end = comp.end }
        return draftRect(day: day, comp.start, end)
    }
    func onComposeBottomEdge(at point: NSPoint) -> Bool {
        guard let rect = composeRect() else { return false }
        return point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.maxY - 8 && point.y <= rect.maxY + 4
    }
    func focusComposeTitle() {
        layoutDraft()
        guard composing != nil, !draftField.isHidden else { return }
        window?.makeFirstResponder(draftField)
        draftField.currentEditor()?.selectedRange = NSRange(location: (draftField.stringValue as NSString).length, length: 0)
    }
    func layoutDraft() {
        syncBlockDrafts()
        if let comp = composing, let day = geometry.dayIndex(comp.start), let rect = composeRect() {
            draftField.isHidden = false
            draftField.textColor = palette.foreground
            draftField.placeholderString = comp.placeholder
            if draftField.stringValue != comp.title { draftField.stringValue = comp.title }
            draftField.setAccessibilityLabel("Título del bloque nuevo")
            draftHint.inline = true; draftHint.text = PlannerDraftHint.compose
            let field = min(PlannerText.titleLine + 2, rect.height - 2)
            draftField.font = field < PlannerText.titleLine ? PlannerText.narrowFont : PlannerText.titleFont
            let end: Date = { if case let .resizeCompose(_, e, _)? = gesture { return e }; return comp.end }()
            if Self.shortDraft(rect) {
                let hours = PlannerText.width(draftHours((comp.start, end)), PlannerText.subFont) + 9 + 8
                draftField.frame = NSRect(x: rect.minX + 14, y: rect.midY - field / 2, width: max(1, rect.width - 28 - hours), height: field)
                draftHint.isHidden = true
            } else {
                let hintW = ceil(PlannerText.width(PlannerDraftHint.compose, PlannerText.labelFont))
                let fitsHint = rect.width - 28 - hintW - 12 >= 140
                draftHint.isHidden = !fitsHint
                if fitsHint {
                    draftField.frame = NSRect(x: rect.minX + 14, y: rect.minY + 7, width: rect.width - 28 - hintW - 12, height: field)
                    draftHint.frame = NSRect(x: rect.maxX - 14 - hintW, y: rect.minY + 7, width: hintW, height: field)
                } else {
                    draftField.frame = NSRect(x: rect.minX + 14, y: rect.minY + 7, width: rect.width - 28, height: field)
                }
            }
            draftHint.needsDisplay = true
            return
        }
        guard let draft, let day = geometry.dayIndex(draft.start) else { draftField.isHidden = true; draftHint.isHidden = true; return }
        draftField.isHidden = false
        draftField.textColor = palette.foreground
        // A task's draft is a row of its block: the field, its minutes and the hint all inside that row.
        if let view = draftBlock.flatMap({ itemViews[$0] }), let parts = view.draftParts(hint: PlannerDraftHint.inlineWidth) {
            draftField.frame = view.convert(parts.field, to: self)
            draftHint.inline = true; draftHint.isHidden = parts.hint == nil
            if let hint = parts.hint { draftHint.frame = view.convert(hint, to: self) }
            draftHint.needsDisplay = true
            return
        }
        let rect = draftRect(day: day, draft.start, draft.end)
        draftHint.inline = false; draftHint.isHidden = false
        // A draft too short for its hours under the title keeps the field centred in it, the hours at its right.
        let field = min(PlannerText.titleLine + 2, rect.height - 2)
        draftField.font = field < PlannerText.titleLine ? PlannerText.narrowFont : PlannerText.titleFont
        if Self.shortDraft(rect) {
            let hours = PlannerText.width(draftHours(draft), PlannerText.subFont) + 9 + 8
            draftField.frame = NSRect(x: rect.minX + 14, y: rect.midY - field / 2, width: max(1, rect.width - 28 - hours), height: field)
        } else {
            draftField.frame = NSRect(x: rect.minX + 14, y: rect.minY + 7, width: rect.width - 28, height: field)
        }
        positionDraftHint(for: rect, day: day)
    }
    private func positionDraftHint(for rect: NSRect, day: Int) {
        // The hint goes under the draft; above it when the item just below would be covered (a draft cut at a meeting).
        let size = draftHint.fittingSize, card = size.height - 8
        let below = NSRect(x: rect.minX, y: min(rect.maxY + 7, bounds.maxY - size.height - 2), width: size.width, height: size.height)
        let above = NSRect(x: rect.minX, y: rect.minY - 7 - card, width: size.width, height: size.height)
        func covers(_ frame: NSRect) -> Bool {
            let box = NSRect(x: frame.minX, y: frame.minY, width: frame.width - 8, height: card)
            return placements.contains { $0.day == day && $0.item.kind != .session && $0.frame.intersects(box) }
        }
        draftHint.frame = covers(below) && above.minY >= 0 && !covers(above) ? above : below
        draftHint.needsDisplay = true
    }
    /// Tells each block whether a task is being dragged or typed into it, so it lays the draft out as one of its rows.
    func syncBlockDrafts() {
        var drafts: [String: PlannerItemView.Draft] = [:]
        if let draft, let id = draftBlock { drafts[id] = .init(minutes: PlannerText.minutes(draft.start, draft.end), editing: true) }
        if case let .create(day, from, to)? = gesture, case let span = createSpan(day: day, from: from, to: to), let block = span.block, span.end > span.start {
            drafts[block.item.id] = .init(minutes: PlannerText.minutes(span.start, span.end), editing: false)
        }
        for (id, view) in itemViews { view.draft = drafts[id] }
    }
    /// A dragged or double-clicked slot waits for its title; nothing is written yet. `noting`: it notes
    /// past work instead of planning a block.
    func beginDraft(_ start: Date, _ end: Date, noting: Bool = false, title: String = "") {
        if composing != nil { (onComposeInterrupt ?? onComposeCancel)(); composing = nil }
        draft = (start, end); draftNotes = noting; hoveredGap = nil; draftField.stringValue = title; draftField.font = PlannerText.titleFont
        draftField.placeholderString = noting ? "¿Qué hiciste?" : "Título"
        draftField.setAccessibilityLabel("Título del bloque nuevo")
        draftHint.text = noting ? PlannerDraftHint.note : PlannerDraftHint.create
        layoutDraft(); redraw()
        window?.makeFirstResponder(draftField)
    }
    func endDraft() {
        draft = nil; draftNotes = false; draftBlock = nil; draftField.isHidden = true; draftHint.isHidden = true; redraw()
        syncBlockDrafts()
        if window?.firstResponder === draftField.currentEditor() { window?.makeFirstResponder(self) }
    }
    /// ↵ creates it with the typed title (empty: nothing); ⌘↵ opens the full editor with it.
    func commitDraft(more: Bool) {
        guard let draft else { return }
        let title = draftField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), noting = draftNotes, block = draftBlock
        endDraft()
        if let block { if !title.isEmpty { onCreateTaskInBlock(block, title, PlannerText.minutes(draft.start, draft.end)) }; return }
        if noting { if !title.isEmpty { onLog(draft.start, draft.end, title) }; return }
        if !title.isEmpty || more { onCreateBlock(draft.start, draft.end, title, more) }
    }
    /// The title typed so far (checks and renders).
    var draftTitle: String {
        get { draftField.stringValue }
        set {
            draftField.stringValue = newValue
            draftField.currentEditor()?.selectedRange = NSRange(location: (newValue as NSString).length, length: 0)
        }
    }

    /// ⌥↑ / ⌥↓ while typing in the inline draft changes its duration in 15-min steps without opening the modal. A new
    /// block stops at the next busy start after its own, as a double click and a drag do (every item but an unplanned
    /// session; a finished block's freed hours are free, `occupiedEnd`); what already sits at the draft's start was
    /// placed there on purpose and does not stop it. `overlap` (⇧⌥↓) runs over the next item on purpose; a draft
    /// already past that limit can still shrink, never grow without ⇧. A task's draft stays inside its block.
    func adjustDraftDuration(step: Int, overlap: Bool = false) {
        guard var current = draft, let day = geometry.dayIndex(current.start) else { return }
        let delta = TimeInterval(PlannerGeometry.snapMinutes * 60 * step)
        let minEnd = current.start.addingTimeInterval(TimeInterval(PlannerGeometry.snapMinutes * 60))
        let next = placements.filter { $0.day == day && $0.item.kind != .session && $0.item.start > current.start
            && $0.item.occupiedEnd > current.start }.map(\.item.start).min()
        let free = overlap ? geometry.dayEnd(day) : max(current.end, min(geometry.dayEnd(day), next ?? geometry.dayEnd(day)))
        let maxEnd = draftBlock.flatMap { id in placements.first { $0.item.id == id }?.item.end } ?? free
        let nextEnd = min(maxEnd, max(minEnd, current.end.addingTimeInterval(delta)))
        guard nextEnd != current.end else { return }
        current.end = nextEnd
        draft = current
        layoutDraft(); redraw()
    }

    func controlTextDidChange(_ notification: Notification) {
        if composing != nil { onComposeTitle(draftField.stringValue) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if composing != nil {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): onComposeCommit(); return true
            case #selector(NSResponder.cancelOperation(_:)): onComposeCancel(); return true
            default: return false
            }
        }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            commitDraft(more: NSApp.currentEvent?.modifierFlags.contains(.command) == true); return true
        case #selector(NSResponder.cancelOperation(_:)): endDraft(); return true
        default: return false
        }
    }

    /// Under this height a draft has no room for its hours under the title: they go at its right, the title centred.
    static func shortDraft(_ rect: NSRect) -> Bool { rect.height < 8 + PlannerText.titleLine + PlannerText.subLine + 2 }
    func draftHours(_ draft: (start: Date, end: Date)) -> String {
        PlannerText.clock(draft.start, state.calendar) + " – " + PlannerText.clock(draft.end, state.calendar)
    }
    func drawComposingDraft(_ rect: NSRect) {
        guard let comp = composing else { return }
        let end: Date = { if case let .resizeCompose(_, e, _)? = gesture { return e }; return comp.end }()
        drawSkyOutline(rect, from: comp.start)
        let text = draftHours((comp.start, end))
        if Self.shortDraft(rect) {
            let width = PlannerText.width(text, PlannerText.subFont)
            PlannerText.draw(text, x: rect.maxX - 16 - width, top: rect.midY - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
            return
        }
        let hoursTop = rect.minY + 8 + PlannerText.titleLine
        PlannerText.draw(text, x: rect.minX + 16, top: hoursTop, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
        guard !comp.tasks.isEmpty else { return }
        let lineH: CGFloat = 15, startY = hoursTop + PlannerText.subLine + 1, maxY = rect.maxY - 4
        let slots = Int(floor((maxY - startY) / lineH))
        guard slots > 0 else { return }
        let availW = max(20, rect.width - 32)
        for index in 0..<min(slots, comp.tasks.count) {
            let y = startY + CGFloat(index) * lineH
            let remaining = comp.tasks.count - index - 1
            if index == slots - 1 && remaining > 0 {
                let badge = "+\(remaining)"
                let badgeW = PlannerText.width(badge, PlannerText.subFont)
                let label = PlannerText.ellipsized(comp.tasks[index], width: max(10, availW - badgeW - 8), font: PlannerText.subFont)
                PlannerText.draw(label, x: rect.minX + 16, top: y, height: lineH, font: PlannerText.subFont, color: palette.foreground.withAlphaComponent(0.85))
                PlannerText.draw(badge, x: rect.maxX - 16 - badgeW, top: y, height: lineH, font: PlannerText.subFont, color: palette.muted)
            } else {
                let label = PlannerText.ellipsized(comp.tasks[index], width: availW, font: PlannerText.subFont)
                PlannerText.draw(label, x: rect.minX + 16, top: y, height: lineH, font: PlannerText.subFont, color: palette.foreground.withAlphaComponent(0.85))
            }
        }
    }
    func drawTitledDraft(_ rect: NSRect) {
        guard let draft else { return }
        drawSkyOutline(rect, from: draft.start)
        let text = draftHours(draft)
        if Self.shortDraft(rect) {
            let width = PlannerText.width(text, PlannerText.subFont)
            PlannerText.draw(text, x: rect.maxX - 16 - width, top: rect.midY - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
            return
        }
        PlannerText.draw(text, x: rect.minX + 16, top: rect.minY + 8 + PlannerText.titleLine, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
    }
    // MARK: a task inside an own block (never a Google event over it)

    /// The own block, not done and not finished, whose hours hold `date` on `day`: a slot there becomes a task in it.
    /// A finished block takes no new task: its worked part only opens its card (↻ is the way back into it) and its
    /// hours after its session (`PlannerItem.occupiedEnd`) are free time.
    func taskBlock(day: Int, at date: Date) -> PlannerPlacement? {
        placements.first { $0.day == day && $0.item.kind == .block && $0.item.editable && !$0.item.done && !$0.item.finished
            && $0.item.start <= date && date < $0.item.end }
    }
    /// `date`, or later when it falls in a finished block's worked time just before its freed hours: the session's end
    /// rounded up to the minute, so a new block in the freed hours never starts inside what was worked.
    func freeStart(day: Int, _ date: Date) -> Date {
        let finished = placements.filter { $0.day == day && $0.item.editable && $0.item.freedFrom != nil }.map(\.item)
        guard let freed = finished.first(where: { $0.start <= date && date < $0.occupiedEnd })?.occupiedEnd else { return date }
        let minute = state.calendar.dateInterval(of: .minute, for: freed)
        return minute.map { $0.start == freed ? freed : $0.end } ?? freed
    }
    /// The part of `from…to` a new block may take: it stops at the first item it would run into (own blocks, someone
    /// else's Google events and blocks; never an unplanned session, which only tells what happened), a
    /// finished block only up to its session's end (`occupiedEnd`). ⇧ skips this (`createAllowsOverlap`).
    func freeSpan(day: Int, from: Date, to: Date) -> (start: Date, end: Date) {
        var start = min(from, to), end = max(from, to)
        let blocks = placements.filter { $0.day == day && $0.item.kind != .session }.map(\.item)
        if to >= from {
            if let next = blocks.filter({ $0.occupiedEnd > from && $0.start < end }).map(\.start).min() { end = max(start, min(end, next)) }
        } else if let previous = blocks.filter({ $0.start < from && $0.occupiedEnd > start }).map(\.occupiedEnd).max() { start = min(end, max(start, previous)) }
        return (start, end)
    }
    /// What a drag from `from` to `to` drafts: a task kept inside the block it starts in, or a block in free time
    /// (with ⇧ held, allows creating an overlapping block directly).
    func createSpan(day: Int, from: Date, to: Date) -> (start: Date, end: Date, block: PlannerPlacement?) {
        if !createAllowsOverlap, let block = taskBlock(day: day, at: from) {
            let start = max(min(from, to), block.item.start), end = min(max(from, to), block.item.end)
            return (start, max(start, end), block)
        }
        if createAllowsOverlap {
            return (min(from, to), max(from, to), nil)
        }
        let span = freeSpan(day: day, from: from, to: to)
        return (span.start, span.end, nil)
    }
    /// A double click in a block: half an hour from the clicked slot, inside the block.
    func beginTaskDraft(_ block: PlannerPlacement, at slot: Date) {
        let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
        var start = max(block.item.start, min(slot, block.item.end.addingTimeInterval(-step)))
        let end = min(block.item.end, start.addingTimeInterval(1800))
        start = min(start, max(block.item.start, end.addingTimeInterval(-step)))
        beginTaskDraft(block, start, end)
    }
    func beginTaskDraft(_ block: PlannerPlacement, _ start: Date, _ end: Date) {
        draftBlock = block.item.id
        beginDraft(start, end)
        // The block already says where it goes: a short placeholder, in the rows' font.
        draftField.placeholderString = "Nueva tarea"; draftField.font = PlannerText.bandFont
        draftField.setAccessibilityLabel("Nueva tarea en «\(block.item.title)»")
        draftHint.text = PlannerDraftHint.task
        layoutDraft()
    }
}

/// «↵ crear · ⌘↵ más opciones · esc cancelar» under the draft, on the pop background; a task's draft carries it
/// inline, as plain text at the right of its row (`inline`).
final class PlannerDraftHint: NSView {
    static let create = "↵ crear · ⌘↵ más opciones · esc cancelar", note = "↵ apuntar · esc cancelar", task = "↵ añadir tarea · esc cancelar"
    static let compose = "⌥↓ más largo · ⌘E más opciones"
    static let inlineWidth = ceil(PlannerText.width(task, PlannerText.labelFont))
    var text = PlannerDraftHint.create
    var inline = false { didSet { if inline != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override var fittingSize: NSSize { NSSize(width: ceil(PlannerText.width(text, PlannerText.labelFont)) + 16 + 8, height: 20 + 8) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        if inline {
            PlannerText.draw(text, x: bounds.width - PlannerText.width(text, PlannerText.labelFont), top: (bounds.height - 14) / 2, height: 14,
                             font: PlannerText.labelFont, color: Theme.text2)
            return
        }
        let box = NSRect(x: 0, y: 0, width: bounds.width - 8, height: 20)
        Theme.drawPopover(NSBezierPath(continuousRect: box, radius: 6), blur: 12, offset: 3)
        PlannerText.draw(text, x: 8, top: 3, height: 14, font: PlannerText.labelFont, color: Theme.text2)
    }
}

/// A context-menu entry that runs a closure, with its shortcut shown on the right.
final class PlannerMenuItem: NSMenuItem {
    let run: () -> Void
    init(_ title: String, key: String, modifiers: NSEvent.ModifierFlags, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers; target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func invoke() { run() }
    /// A calendar's colour dot.
    static func swatch(_ color: NSColor, dashed: Bool) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            if dashed { circle.setLineDash([2, 1.5], count: 2, phase: 0); circle.lineWidth = 1.2; color.setStroke(); circle.stroke() }
            else { color.setFill(); circle.fill() }
            return true
        }
    }
}
