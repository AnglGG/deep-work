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
    func layoutDraft() {
        syncBlockDrafts()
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
        let field = PlannerText.titleLine + 2
        if Self.shortDraft(rect) {
            let hours = PlannerText.width(draftHours(draft), PlannerText.subFont) + 9 + 8
            draftField.frame = NSRect(x: rect.minX + 7, y: rect.midY - field / 2, width: max(1, rect.width - 14 - hours), height: field)
        } else {
            draftField.frame = NSRect(x: rect.minX + 7, y: rect.minY + 4, width: rect.width - 14, height: field)
        }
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
    /// A dragged or double-clicked slot waits for its title; nothing is written yet. With `log` it notes past
    /// time instead of planning a block: what was done (`.work`) or the time lost on an app (`.waste`).
    func beginDraft(_ start: Date, _ end: Date, log: PlannerLog? = nil, title: String = "") {
        draft = (start, end); draftLog = log; draftField.stringValue = title; draftField.font = PlannerText.titleFont
        draftField.placeholderString = log == .work ? "¿Qué hiciste?" : log == .waste ? "¿En qué app?" : "Título"
        draftField.setAccessibilityLabel("Título del bloque nuevo")
        draftHint.text = log == nil ? PlannerDraftHint.create : PlannerDraftHint.note
        layoutDraft(); needsDisplay = true; overlay.needsDisplay = true
        window?.makeFirstResponder(draftField)
    }
    func endDraft() {
        draft = nil; draftLog = nil; draftBlock = nil; draftField.isHidden = true; draftHint.isHidden = true; needsDisplay = true; overlay.needsDisplay = true
        syncBlockDrafts()
        if window?.firstResponder === draftField.currentEditor() { window?.makeFirstResponder(self) }
    }
    /// ↵ creates it with the typed title (empty: nothing); ⌘↵ opens the full editor with it.
    func commitDraft(more: Bool) {
        guard let draft else { return }
        let title = draftField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), log = draftLog, block = draftBlock
        endDraft()
        if let block { if !title.isEmpty { onCreateTaskInBlock(block, title, PlannerText.minutes(draft.start, draft.end)) }; return }
        if let log { if !title.isEmpty { onLog(draft.start, draft.end, title, log) }; return }
        if !title.isEmpty || more { onCreateBlock(draft.start, draft.end, title, more) }
    }
    /// The title typed so far (checks and renders).
    var draftTitle: String {
        get { draftField.stringValue }
        set {
            draftField.stringValue = newValue; needsDisplay = true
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
        layoutDraft(); needsDisplay = true; overlay.needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            commitDraft(more: NSApp.currentEvent?.modifierFlags.contains(.command) == true); return true
        case #selector(NSResponder.cancelOperation(_:)): endDraft(); return true
        default: return false
        }
    }

    /// Under this height a draft has no room for its hours under the title: they go at its right, the title centred.
    static func shortDraft(_ rect: NSRect) -> Bool { rect.height < 5 + PlannerText.titleLine + 2 + PlannerText.subLine + 2 }
    func draftHours(_ draft: (start: Date, end: Date)) -> String {
        PlannerText.clock(draft.start, state.calendar) + " – " + PlannerText.clock(draft.end, state.calendar)
    }
    func drawTitledDraft(_ rect: NSRect) {
        let path = NSBezierPath(continuousRect: rect.insetBy(dx: 0.75, dy: 0.75), radius: 7.25); path.lineWidth = 1.5
        Theme.activeBackground.setFill(); path.fill(); palette.active.setStroke(); path.stroke()
        guard let draft else { return }
        let text = draftHours(draft)
        if Self.shortDraft(rect) {
            let width = PlannerText.width(text, PlannerText.subFont)
            PlannerText.draw(text, x: rect.maxX - 9 - width, top: rect.midY - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
            return
        }
        PlannerText.draw(text, x: rect.minX + 9, top: rect.minY + 5 + PlannerText.titleLine + 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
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
    /// else's Google events and blocks, routines; never an unplanned session, which only tells what happened), a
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
    /// The block's old place while it moves: dashed outline and its title at low contrast.
    func drawGhost(_ frame: NSRect, title: String) {
        let path = NSBezierPath(continuousRect: frame.insetBy(dx: 0.5, dy: 0.5), radius: 7.5)
        path.setLineDash([4.5, 3], count: 2, phase: 0); palette.border.setStroke(); path.stroke()
        let line = PlannerText.ellipsized(title, width: frame.width - 18, font: PlannerText.titleFont)
        PlannerText.draw(line, x: frame.minX + 9, top: frame.minY + 6, height: PlannerText.titleLine, font: PlannerText.titleFont, color: palette.muted.withAlphaComponent(0.6))
    }
}

/// «↵ crear · ⌘↵ más opciones · esc cancelar» under the draft, on the pop background; a task's draft carries it
/// inline, as plain text at the right of its row (`inline`).
final class PlannerDraftHint: NSView {
    static let create = "↵ crear · ⌘↵ más opciones · esc cancelar", note = "↵ apuntar · esc cancelar", task = "↵ añadir tarea · esc cancelar"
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
    /// The colour dot of «Color ▸» (dashed ring for the calendar's own colour).
    static func swatch(_ color: NSColor, dashed: Bool) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            if dashed { circle.setLineDash([2, 1.5], count: 2, phase: 0); circle.lineWidth = 1.2; color.setStroke(); circle.stroke() }
            else { color.setFill(); circle.fill() }
            return true
        }
    }
}
