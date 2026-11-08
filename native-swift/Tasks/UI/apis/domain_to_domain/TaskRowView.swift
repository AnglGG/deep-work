import AppKit

/// One task (Akiflow/Woday-like row): completion checkbox, title, origin named in text with its dot, project,
/// estimate, due, discreet priority, «aplazada N veces» and its subtasks inside. `compact` is the one-line
/// variant for ⌘K. Done tasks are dimmed, never struck through.
public final class TaskRowView: NSView, NSDraggingSource, NSTextFieldDelegate {
    public private(set) var item: TaskItem
    public let compact: Bool
    public var aiMode: Bool { didSet { rebuild() } }
    public var onComplete: (String) -> Void = { _ in }
    public var onEdit: (String, [TaskChange]) -> Void = { _, _ in }
    /// Task id, its estimate in minutes (nil: the composition picks the dial's duration) and ⌥ (open the session panel).
    public var onStart: (String, Int?, Bool) -> Void = { _, _, _ in }
    public var onKeepMine: (String) -> Void = { _ in }
    var onToggleSubtasks: (String) -> Void = { _ in }
    var onResize: () -> Void = {}
    var onMove: (Int) -> Void = { _ in }

    private(set) var children: [TaskItem] = []
    private(set) var state: TaskRowState?
    private(set) var expanded = false
    var today: Date
    var calendar: Calendar
    /// Day key the row is listed under; its due text then shows only the time.
    var omitDay: String?
    let style: TaskStyle

    private(set) var checkbox: TaskButton?
    let playButton: TaskButton
    private(set) var subtasksButton: TaskButton?
    private(set) var keepButton: TaskButton?
    private(set) var childBoxes: [TaskButton] = []
    /// `base` is the task as it was when editing began: only fields the user changed are emitted, so a refresh
    /// that arrives meanwhile is never reverted.
    struct Editor { let title: NSTextField, due: NSTextField, duration: NSTextField; let base: TaskItem; var error: String? }
    private(set) var editor: Editor?
    private(set) var hovered = false { didSet { if hovered != oldValue { syncPlay(); needsDisplay = true } } }
    private var dragStart: NSPoint?

    public convenience init(item: TaskItem, today: Date, calendar: Calendar = .current, compact: Bool = false, aiMode: Bool = false, dark: Bool = false) {
        self.init(item: item, today: today, calendar: calendar, compact: compact, aiMode: aiMode, style: TaskStyle(dark: dark))
    }
    init(item: TaskItem, today: Date, calendar: Calendar, compact: Bool, aiMode: Bool, style: TaskStyle) {
        self.item = item; self.today = today; self.calendar = calendar; self.compact = compact; self.aiMode = aiMode; self.style = style
        playButton = TaskButton(.play, label: "Empezar «\(item.title)»", style: style) {}
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 50))
        playButton.handler = { [weak self] in self?.start(alt: NSApp.currentEvent?.modifierFlags.contains(.option) ?? false) }
        playButton.toolTip = "Empezar · ⌥ clic: panel de sesión"
        addSubview(playButton)
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    func configure(item: TaskItem, children: [TaskItem], state: TaskRowState?, expanded: Bool, omitDay: String?) {
        guard item != self.item || children != self.children || state != self.state || expanded != self.expanded || omitDay != self.omitDay else { return }
        self.item = item; self.children = children; self.state = state; self.expanded = expanded; self.omitDay = omitDay
        rebuild()
    }

    // MARK: Layout

    static let compactHeight: CGFloat = 32, baseHeight: CGFloat = 50, stateHeight: CGFloat = 28, childHeight: CGFloat = 28, editorHeight: CGFloat = 92
    var textX: CGFloat { aiMode ? 12 : (compact ? 34 : 38) }
    public var preferredHeight: CGFloat {
        if compact { return Self.compactHeight }
        if editor != nil { return Self.editorHeight }
        return Self.baseHeight + stateBlockHeight + (expanded ? CGFloat(children.count) * Self.childHeight + 4 : 0)
    }
    /// State line; a conflict whose text and «Quedarme con esta» do not fit side by side puts the button below.
    var stateBlockHeight: CGFloat { state == nil ? 0 : conflictStacked ? Self.stateHeight + 26 : Self.stateHeight }
    var conflictStacked: Bool {
        guard state == .conflict else { return false }
        let text = style.width(TaskText.state(.conflict, origin: item.origin), style.font(11))
        return text + style.width("Quedarme con esta", style.font(11, .medium)) + 20 + 16 > bounds.width - textX - 8
    }
    var dueText: String? {
        TaskText.due(item.due, today: today, calendar: calendar, omitDay: compact ? nil : omitDay)
    }

    func rebuild() {
        for view in [checkbox, subtasksButton, keepButton].compactMap({ $0 }) + childBoxes { view.removeFromSuperview() }
        checkbox = nil; subtasksButton = nil; keepButton = nil; childBoxes = []
        let title = item.title
        if !aiMode {
            let box = TaskButton(.checkbox(done: item.completed, small: false),
                                 label: item.completed ? "Marcar como pendiente «\(title)»" : "Completar «\(title)»", style: style) { [weak self] in self?.toggleComplete() }
            addSubview(box); checkbox = box
        }
        if !compact, !children.isEmpty {
            let button = TaskButton(.text(prominent: false), title: (expanded ? "▾ " : "▸ ") + TaskText.subtasks(children),
                                    label: expanded ? "Ocultar subtareas" : "Mostrar \(children.count) subtareas", style: style) { [weak self] in
                guard let self else { return }; onToggleSubtasks(item.id)
            }
            addSubview(button); subtasksButton = button
            if expanded && !aiMode {
                for child in children {
                    let box = TaskButton(.checkbox(done: child.completed, small: true),
                                         label: child.completed ? "Marcar como pendiente «\(child.title)»" : "Completar «\(child.title)»", style: style) { [weak self] in
                        child.completed ? self?.onEdit(child.id, [.uncomplete]) : self?.onComplete(child.id)
                    }
                    addSubview(box); childBoxes.append(box)
                }
            }
        }
        if state == .conflict {
            let button = TaskButton(.text(prominent: true), title: "Quedarme con esta", label: "Quedarme con esta", style: style) { [weak self] in
                guard let self else { return }; onKeepMine(item.id)
            }
            addSubview(button); keepButton = button
        }
        playButton.setAccessibilityLabel("Empezar «\(title)»")
        toolTip = item.title
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel(TaskText.accessibility(item, children: children, state: state, today: today, calendar: calendar))
        setAccessibilityCustomActions(customActions())
        frame.size.height = preferredHeight
        needsLayout = true; needsDisplay = true; syncPlay()
    }

    public override func layout() {
        super.layout()
        let w = bounds.width
        if compact {
            checkbox?.frame = NSRect(x: 5, y: 4, width: 24, height: 24)
            playButton.frame = .zero
            return
        }
        checkbox?.frame = NSRect(x: 6, y: 6, width: 28, height: 28)
        playButton.frame = NSRect(x: w - 10 - dueWidth - (dueWidth > 0 ? 6 : 0) - 24, y: 5, width: 24, height: 24)
        if let button = subtasksButton {
            let width = style.width(button.title, style.font(11, .medium)) + 12
            button.frame = NSRect(x: w - 4 - width, y: 24, width: width, height: 24)
        }
        if let button = keepButton {
            let width = style.width(button.title, style.font(11, .medium)) + 20
            button.frame = conflictStacked ? NSRect(x: textX - 4, y: Self.baseHeight + 22, width: width, height: 24)
                : NSRect(x: w - 8 - width, y: Self.baseHeight - 2, width: width, height: 24)
        }
        let childTop = Self.baseHeight + stateBlockHeight
        for (index, box) in childBoxes.enumerated() {
            box.frame = NSRect(x: textX - 5, y: childTop + CGFloat(index) * Self.childHeight + 2, width: 24, height: 24)
        }
        if let editor {
            editor.title.frame = NSRect(x: textX + 6, y: 10, width: w - textX - 22, height: 20)
            let dueWidth = min(180, (w - textX - 24) * 0.58)
            editor.due.frame = NSRect(x: textX + 6, y: 42, width: dueWidth - 12, height: 18)
            editor.duration.frame = NSRect(x: textX + dueWidth + 14, y: 42, width: w - textX - dueWidth - 36, height: 18)
        }
    }
    private var dueWidth: CGFloat { dueText.map { style.width($0, style.digits(12)) } ?? 0 }

    // MARK: Drawing

    public override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width
        let focused = window?.firstResponder === self
        if editor != nil || hovered {
            style.soft.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 8, yRadius: 8).fill()
        }
        if focused {
            style.foreground.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 2.75, dy: 1.75), xRadius: 8, yRadius: 8); ring.lineWidth = 1.5; ring.stroke()
        }
        if let editor { drawEditor(editor, width: w); return }
        let titleColor = item.completed ? style.muted : style.foreground
        if compact { drawCompact(width: w, titleColor: titleColor); return }

        let due = dueText, dueWidth = self.dueWidth
        if let due {
            style.draw(due, in: NSRect(x: w - 10 - dueWidth, y: 9, width: dueWidth, height: 17), font: style.digits(12), color: style.muted)
        }
        let titleRight = playButton.isHidden ? w - 10 - dueWidth - (due == nil ? 0 : 8) : playButton.frame.minX - 6
        style.draw(item.title, in: NSRect(x: textX, y: 7, width: titleRight - textX, height: 18),
                   font: style.font(13), color: titleColor)
        let metaRight = subtasksButton.map { $0.frame.minX - 4 } ?? (w - 10)
        drawOrigin(at: NSPoint(x: textX, y: 29), maxX: metaRight, extra: TaskText.details(item))

        if let state {
            let text = TaskText.state(state, origin: item.origin)
            let right = conflictStacked ? w - 10 : keepButton.map { $0.frame.minX - 8 } ?? (w - 10)
            style.draw(text, in: NSRect(x: textX, y: Self.baseHeight + 2, width: right - textX, height: 16), font: style.font(11),
                       color: state == .pending ? style.muted : style.danger)
        }
        if expanded {
            let top = Self.baseHeight + stateBlockHeight
            for (index, child) in children.enumerated() {
                let y = top + CGFloat(index) * Self.childHeight
                let x = textX + (aiMode ? 16 : 24)
                var right = w - 10
                if let minutes = child.estimateMinutes {
                    let text = TaskText.duration(minutes), width = style.width(text, style.digits(11))
                    style.draw(text, in: NSRect(x: w - 10 - width, y: y + 8, width: width, height: 15), font: style.digits(11), color: style.muted)
                    right -= width + 8
                }
                style.draw(child.title, in: NSRect(x: x, y: y + 6, width: right - x, height: 17), font: style.font(12),
                           color: child.completed || item.completed ? style.muted : style.foreground)
            }
        }
    }

    /// Dot, origin name and then the rest, so the origin is the last thing to be truncated.
    @discardableResult
    private func drawOrigin(at point: NSPoint, maxX: CGFloat, extra: [String]) -> CGFloat {
        style.origin(item.origin).setFill()
        NSBezierPath(ovalIn: NSRect(x: point.x, y: point.y + 4.5, width: 7, height: 7)).fill()
        let name = TaskText.origin(item.origin), font = style.font(11)
        let nameWidth = min(style.width(name, font), maxX - point.x - 11)
        style.draw(name, in: NSRect(x: point.x + 11, y: point.y, width: max(0, nameWidth), height: 15), font: style.font(11, .medium), color: style.muted)
        let x = point.x + 11 + nameWidth + 1
        if !extra.isEmpty, maxX - x > 12 {
            style.draw(" · " + extra.joined(separator: " · "), in: NSRect(x: x, y: point.y, width: maxX - x, height: 15), font: font, color: style.muted)
        }
        return x
    }

    private func drawCompact(width w: CGFloat, titleColor: NSColor) {
        let font = style.font(11)
        var parts = [item.project, dueText ?? ""].filter { !$0.isEmpty }
        func metaWidth() -> CGFloat {
            11 + style.width(TaskText.origin(item.origin), style.font(11, .medium)) + (parts.isEmpty ? 0 : style.width(" · " + parts.joined(separator: " · "), font)) + 2
        }
        if metaWidth() > w * 0.5, !item.project.isEmpty { parts.removeFirst() }
        let meta = min(metaWidth(), w * 0.55), x = w - 10 - meta
        drawOrigin(at: NSPoint(x: x, y: 9), maxX: w - 10, extra: parts)
        style.draw(item.title, in: NSRect(x: textX, y: 7, width: x - textX - 10, height: 18), font: style.font(13), color: titleColor)
    }

    private func drawEditor(_ editor: Editor, width w: CGFloat) {
        for field in [editor.title, editor.due, editor.duration] {
            let box = NSBezierPath(roundedRect: field.frame.insetBy(dx: -6, dy: -3), xRadius: 6, yRadius: 6)
            style.background.setFill(); box.fill(); box.lineWidth = 1
            (window?.firstResponder === field.currentEditor() ? style.foreground : style.control).setStroke(); box.stroke()
        }
        let hint = editor.error ?? "Intro guarda · Esc cancela"
        style.draw(hint, in: NSRect(x: textX, y: 68, width: w - textX - 10, height: 16), font: style.font(11),
                   color: editor.error == nil ? style.muted : style.danger)
    }

    // MARK: Actions

    func toggleComplete() {
        guard !aiMode else { return }
        item.completed ? onEdit(item.id, [.uncomplete]) : onComplete(item.id)
    }
    func start(alt: Bool) { onStart(item.id, item.estimateMinutes, alt) }

    private func syncPlay() {
        playButton.isHidden = compact || editor != nil || !(hovered || window?.firstResponder === self)
    }
    public override func becomeFirstResponder() -> Bool { needsDisplay = true; DispatchQueue.main.async { [weak self] in self?.syncPlay() }; return true }
    public override func resignFirstResponder() -> Bool { needsDisplay = true; DispatchQueue.main.async { [weak self] in self?.syncPlay() }; return true }

    private func customActions() -> [NSAccessibilityCustomAction] {
        var actions: [NSAccessibilityCustomAction] = [
            NSAccessibilityCustomAction(name: "Empezar") { [weak self] in self?.start(alt: false); return true },
            NSAccessibilityCustomAction(name: "Abrir el panel de sesión") { [weak self] in self?.start(alt: true); return true },
        ]
        if !compact { actions.append(NSAccessibilityCustomAction(name: "Editar") { [weak self] in self?.beginEditing(); return true }) }
        if !aiMode {
            actions.append(NSAccessibilityCustomAction(name: item.completed ? "Marcar como pendiente" : "Completar") { [weak self] in self?.toggleComplete(); return true })
        }
        if state == .conflict { actions.append(NSAccessibilityCustomAction(name: "Quedarme con esta") { [weak self] in
            guard let self else { return false }; onKeepMine(item.id); return true }) }
        return actions
    }

    // MARK: Mouse and keyboard

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    public override func mouseEntered(with event: NSEvent) { hovered = true }
    public override func mouseExited(with event: NSEvent) { hovered = false }

    public override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { beginEditing(); return }
        dragStart = convert(event.locationInWindow, from: nil)
        if editor == nil { window?.makeFirstResponder(self) }
    }
    public override func mouseDragged(with event: NSEvent) {
        guard editor == nil, let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        dragStart = nil
        let dragging = NSDraggingItem(pasteboardWriter: pasteboardItem())
        dragging.setDraggingFrame(bounds, contents: snapshot())
        beginDraggingSession(with: [dragging], event: event, source: self)
    }
    public override func mouseUp(with event: NSEvent) { dragStart = nil }

    /// What a drag carries: the task id under `TasksUI.dragType`, and the title as plain text.
    public func pasteboardItem() -> NSPasteboardItem {
        let value = NSPasteboardItem()
        value.setString(item.id, forType: TasksUI.dragType)
        value.setString(item.title, forType: .string)
        return value
    }
    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .generic] : []
    }
    private func snapshot() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) { cacheDisplay(in: bounds, to: rep); image.addRepresentation(rep) }
        return image
    }

    public override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: beginEditing()
        case 49: toggleComplete()
        case 125: onMove(1)
        case 126: onMove(-1)
        default: super.keyDown(with: event)
        }
    }

    // MARK: Inline editing (title, date, estimate); Intro saves, Esc cancels

    public func beginEditing() {
        guard !compact, editor == nil else { return }
        func field(_ value: String, _ label: String, _ placeholder: String, size: CGFloat) -> NSTextField {
            let field = NSTextField(string: value)
            field.isBordered = false; field.isBezeled = false; field.drawsBackground = false; field.focusRingType = .none
            field.font = size == 13 ? style.font(13) : style.digits(size); field.textColor = style.foreground
            field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [.font: style.font(size), .foregroundColor: style.muted])
            field.setAccessibilityLabel(label); field.delegate = self; field.cell?.lineBreakMode = .byTruncatingTail
            addSubview(field); return field
        }
        let editor = Editor(title: field(item.title, "Título", "Título", size: 13),
                            due: field(TaskText.editableDue(item.due, today: today, calendar: calendar), "Fecha", "Fecha: hoy 9:30, 12/11", size: 12),
                            duration: field(item.estimateMinutes.map(TaskText.duration) ?? "", "Duración", "Duración: 45 min", size: 12),
                            base: item)
        editor.title.nextKeyView = editor.due; editor.due.nextKeyView = editor.duration; editor.duration.nextKeyView = editor.title
        self.editor = editor
        frame.size.height = preferredHeight; syncPlay(); needsLayout = true; needsDisplay = true
        onResize()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(editor.title)
    }

    func commitEditing() {
        guard var editor else { return }
        do {
            let changes = try TaskText.changes(editor.base, title: editor.title.stringValue, due: editor.due.stringValue,
                                               duration: editor.duration.stringValue, today: today, calendar: calendar)
            endEditing()
            if !changes.isEmpty { onEdit(item.id, changes) }
        } catch let error as TaskText.EditError {
            editor.error = TaskText.message(error); self.editor = editor; needsDisplay = true
            let field = error == .title ? editor.title : error == .due ? editor.due : editor.duration
            window?.makeFirstResponder(field)
        } catch {}
    }

    func cancelEditing() { endEditing() }

    private func endEditing() {
        guard let editor else { return }
        let hadFocus = [editor.title, editor.due, editor.duration].contains { window?.firstResponder === $0.currentEditor() }
        for field in [editor.title, editor.due, editor.duration] { field.delegate = nil; field.removeFromSuperview() }
        self.editor = nil
        frame.size.height = preferredHeight; needsLayout = true; needsDisplay = true
        if hadFocus || window?.firstResponder == nil || window?.firstResponder === window { window?.makeFirstResponder(self) }
        syncPlay(); onResize()
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): commitEditing(); return true
        case #selector(NSResponder.cancelOperation(_:)): cancelEditing(); return true
        default: return false
        }
    }
    public func controlTextDidBeginEditing(_ notification: Notification) { needsDisplay = true }
    public func controlTextDidEndEditing(_ notification: Notification) { needsDisplay = true }
}
