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
        if let block = draftBlock.flatMap({ id in placements.first { $0.item.id == id } }) { return blockDraftRect(block, start, end) }
        return geometry.box(start, end, day: day, x: geometry.columnX(day) + 5, width: geometry.columnWidth - 9, minimum: PlannerGeometry.minimumHeight)
    }
    func layoutDraft() {
        guard let draft, let day = geometry.dayIndex(draft.start) else { draftField.isHidden = true; draftHint.isHidden = true; return }
        let rect = draftRect(day: day, draft.start, draft.end)
        draftField.isHidden = false; draftHint.isHidden = false
        draftField.textColor = palette.foreground
        draftField.frame = NSRect(x: rect.minX + 7, y: rect.minY + 4, width: rect.width - 14, height: PlannerText.titleLine + 2)
        let size = draftHint.fittingSize
        draftHint.frame = NSRect(x: rect.minX, y: min(rect.maxY + 7, bounds.maxY - size.height - 2), width: size.width, height: size.height)
        draftHint.needsDisplay = true
    }
    /// A dragged or double-clicked slot waits for its title; nothing is written yet. With `log` it notes past
    /// time instead of planning a block: what was done (`.work`) or the time lost on an app (`.waste`).
    func beginDraft(_ start: Date, _ end: Date, log: PlannerLog? = nil, title: String = "") {
        draft = (start, end); draftLog = log; draftField.stringValue = title
        draftField.placeholderString = log == .work ? "¿Qué hiciste?" : log == .waste ? "¿En qué app?" : "Título"
        draftHint.text = log == nil ? PlannerDraftHint.create : PlannerDraftHint.note
        layoutDraft(); needsDisplay = true; overlay.needsDisplay = true
        window?.makeFirstResponder(draftField)
    }
    func endDraft() {
        draft = nil; draftLog = nil; draftBlock = nil; draftField.isHidden = true; draftHint.isHidden = true; needsDisplay = true; overlay.needsDisplay = true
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

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            commitDraft(more: NSApp.currentEvent?.modifierFlags.contains(.command) == true); return true
        case #selector(NSResponder.cancelOperation(_:)): endDraft(); return true
        default: return false
        }
    }

    func drawTitledDraft(_ rect: NSRect) {
        let path = NSBezierPath(continuousRect: rect.insetBy(dx: 0.75, dy: 0.75), radius: 7.25); path.lineWidth = 1.5
        Theme.activeBackground.setFill(); path.fill(); palette.active.setStroke(); path.stroke()
        guard let draft else { return }
        let text = draftBlock != nil ? PlannerText.duration(PlannerText.minutes(draft.start, draft.end)) + " de atención"
            : PlannerText.clock(draft.start, state.calendar) + " – " + PlannerText.clock(draft.end, state.calendar)
        guard draftBlock == nil || rect.height >= 5 + PlannerText.titleLine + 2 + PlannerText.subLine else { return }
        PlannerText.draw(text, x: rect.minX + 9, top: rect.minY + 5 + PlannerText.titleLine + 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.muted)
    }
    // MARK: a task inside an own block (never a Google event over it)

    /// The own, not yet done block whose hours hold `date` on `day`: a slot there becomes a task in it.
    func taskBlock(day: Int, at date: Date) -> PlannerPlacement? {
        placements.first { $0.day == day && $0.item.kind == .block && $0.item.editable && !$0.item.done && $0.item.start <= date && date < $0.item.end }
    }
    /// The part of `from…to` a new block may take: it stops at the first own block it would run into.
    func freeSpan(day: Int, from: Date, to: Date) -> (start: Date, end: Date) {
        var start = min(from, to), end = max(from, to)
        let blocks = placements.filter { $0.day == day && $0.item.kind == .block && $0.item.editable }.map(\.item)
        if to >= from {
            if let next = blocks.filter({ $0.end > from && $0.start < end }).map(\.start).min() { end = max(start, min(end, next)) }
        } else if let previous = blocks.filter({ $0.start < from && $0.end > start }).map(\.end).max() { start = min(end, max(start, previous)) }
        return (start, end)
    }
    /// What a drag from `from` to `to` drafts: a task kept inside the block it starts in, or a block in free time.
    func createSpan(day: Int, from: Date, to: Date) -> (start: Date, end: Date, block: PlannerPlacement?) {
        if let block = taskBlock(day: day, at: from) {
            let start = max(min(from, to), block.item.start), end = min(max(from, to), block.item.end)
            return (start, max(start, end), block)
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
        draftField.placeholderString = "Tarea en «\(block.item.title)»"
        draftHint.text = PlannerDraftHint.task
        layoutDraft()
    }
    /// A task's draft inside its block: the block's width less a margin, at least one title row, never past the box.
    func blockDraftRect(_ block: PlannerPlacement, _ start: Date, _ end: Date) -> NSRect {
        var rect = geometry.box(start, end, day: block.day, x: block.frame.minX + 4, width: max(1, block.frame.width - 8), minimum: 24)
        rect.size.height = min(rect.height, block.frame.height - 4)
        rect.origin.y = max(block.frame.minY + 2, min(rect.minY, block.frame.maxY - 2 - rect.height))
        return rect
    }
    /// Drafts of tasks in blocks, drawn over their block (the overlay calls this).
    func drawBlockDrafts() {
        if case let .create(day, from, to)? = gesture, case let span = createSpan(day: day, from: from, to: to), let block = span.block, span.end > span.start {
            let rect = blockDraftRect(block, span.start, span.end)
            let path = NSBezierPath(continuousRect: rect.insetBy(dx: 0.75, dy: 0.75), radius: 6.25); path.lineWidth = 1.5
            palette.startFill.setFill(); path.fill(); path.setLineDash([4.5, 3], count: 2, phase: 0); palette.active.setStroke(); path.stroke()
            let text = PlannerText.duration(PlannerText.minutes(span.start, span.end)) + " de atención"
            PlannerText.draw(PlannerText.ellipsized(text, width: rect.width - 14, font: PlannerText.subFont), x: rect.minX + 7, top: rect.minY + 4,
                             height: PlannerText.subLine, font: PlannerText.subFont, color: palette.foreground)
        }
        if let draft, draftBlock != nil, let day = geometry.dayIndex(draft.start) { drawTitledDraft(draftRect(day: day, draft.start, draft.end)) }
    }

    /// The block's old place while it moves: dashed outline and its title at low contrast.
    func drawGhost(_ frame: NSRect, title: String) {
        let path = NSBezierPath(continuousRect: frame.insetBy(dx: 0.5, dy: 0.5), radius: 7.5)
        path.setLineDash([4.5, 3], count: 2, phase: 0); palette.border.setStroke(); path.stroke()
        let line = PlannerText.ellipsized(title, width: frame.width - 18, font: PlannerText.titleFont)
        PlannerText.draw(line, x: frame.minX + 9, top: frame.minY + 6, height: PlannerText.titleLine, font: PlannerText.titleFont, color: palette.muted.withAlphaComponent(0.6))
    }
}

/// «↵ crear · ⌘↵ más opciones · esc cancelar» under the draft, on the pop background.
final class PlannerDraftHint: NSView {
    static let create = "↵ crear · ⌘↵ más opciones · esc cancelar", note = "↵ apuntar · esc cancelar", task = "↵ añadir tarea · esc cancelar"
    var text = PlannerDraftHint.create
    override var isFlipped: Bool { true }
    override var fittingSize: NSSize { NSSize(width: ceil(PlannerText.width(text, PlannerText.labelFont)) + 16 + 8, height: 20 + 8) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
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
