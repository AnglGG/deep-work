import AppKit
import TasksDomain

/// One line of «Que no se te olvide»: what, and how far it is. A delivery has the circle of any task; a birthday, a present. A click
/// opens it in its origin; it can be deleted from its menu.
final class TaskMemoRow: NSView, PointerCursor {
    static let height: CGFloat = 34
    let memo: TaskMemo, when: String, style: TaskStyle
    var onOpen: () -> Void = {}, onDelete: () -> Void = {}, onComplete: () -> Void = {}
    private(set) var checkbox: TaskButton?
    /// Asked for and not answered yet: a second press must not reopen it.
    private var closing = false
    /// In place of when it is, and the whole reason.
    private var trouble: (short: String?, reason: String)?
    private lazy var feedback = ControlFeedback(self, scales: false)

    init(_ memo: TaskMemo, when: String, style: TaskStyle) {
        self.memo = memo; self.when = when; self.style = style
        super.init(frame: .zero)
        toolTip = memo.title
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(memo.title + ", " + when)
        _ = feedback
        guard !memo.yearly else { return }
        let box = TaskButton(.checkbox(done: false, small: false), label: "Completar «\(memo.title)»", style: style) { [weak self] in self?.complete() }
        box.frame = NSRect(x: TaskRowView.leading - 4, y: (Self.height - TaskRowView.circle - 8) / 2, width: TaskRowView.circle + 8, height: TaskRowView.circle + 8)
        addSubview(box); checkbox = box
    }
    /// Checked at once, as a task's row; `settle` opens it again if its origin refuses.
    func complete() {
        guard let checkbox, !closing else { return }
        closing = true; checkbox.kind = .checkbox(done: true, small: false)
        Motion.reveal(checkbox, rise: 0, scale: 0.6, spring: .snappy)
        onComplete()
    }
    func settle(_ state: TaskRowState?, origin: TaskOrigin) {
        if state != .pending { closing = false; checkbox?.kind = .checkbox(done: false, small: false) }
        let new: (short: String?, reason: String)? = switch state {
        case nil, .pending: nil
        case .failed: ("no se guardó", TaskText.state(state!, origin: origin))
        case .conflict: ("cambió fuera", TaskText.state(state!, origin: origin))
        case .undoRefused: (nil, TaskText.state(state!, origin: origin))
        }
        guard new?.reason != trouble?.reason else { return }
        trouble = new; toolTip = new?.reason ?? memo.title
        setAccessibilityLabel([memo.title, when, new?.reason].compactMap { $0 }.joined(separator: ", ")); needsDisplay = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    func pointerCursor(at point: NSPoint) -> NSCursor? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: TaskRowView.radius)
        feedback.fill(shape)
        let near = memo.daysLeft <= 3, font = style.font(13, near ? .semibold : .regular), words = trouble?.short ?? when, width = style.width(words, font)
        let color = trouble?.short != nil || memo.daysLeft < 0 ? style.overdue : near ? style.dueToday : style.muted
        style.line(words, x: bounds.width - TaskRowView.trailing - width, top: 0, width: width, height: bounds.height, font: font, color: color)
        if memo.yearly, let gift = NSImage(systemSymbolName: "gift", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular).applying(.init(paletteColors: [style.muted]))) {
            gift.draw(in: NSRect(x: TaskRowView.leading + (TaskRowView.circle - gift.size.width) / 2, y: (bounds.height - gift.size.height) / 2, width: gift.size.width, height: gift.size.height))
        }
        style.line(memo.title, x: TaskRowView.textX, top: 0, width: bounds.width - TaskRowView.textX - TaskRowView.trailing - width - 12, height: bounds.height,
                   font: TaskRowView.titleFont, color: style.foreground)
        if window?.firstResponder === self { KeyboardFocus.outline(bounds, radius: TaskRowView.radius) }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(); menu.autoenablesItems = false
        if checkbox != nil { menu.addItem(TaskMenuAction(title: "Completar", keyEquivalent: "") { [weak self] in self?.complete() }) }
        menu.addItem(TaskMenuAction(title: "Abrir", keyEquivalent: "", run: onOpen)); menu.addItem(TaskMenuAction(title: "Eliminar", keyEquivalent: "", run: onDelete))
        return menu
    }
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen() } }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode { case 49 where checkbox != nil: complete(); case 36, 76, 49: onOpen(); case 51, 117: onDelete(); default: super.keyDown(with: event) }
    }
    override func accessibilityPerformPress() -> Bool { onOpen(); return true }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        (checkbox == nil ? [] : [NSAccessibilityCustomAction(name: "Completar") { [weak self] in self?.complete(); return true }])
            + [NSAccessibilityCustomAction(name: "Eliminar") { [weak self] in self?.onDelete(); return true }]
    }
}
