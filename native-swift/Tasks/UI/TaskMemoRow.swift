import AppKit
import TasksDomain

/// One line of «Que no se te olvide»: what, and how far it is. A delivery has the circle of any task; what comes back every
/// year is never done: a present if it is a birthday, a bell if not. A click opens it in its origin; it can be deleted from its menu.
final class TaskMemoRow: NSView, PointerCursor {
    static let height: CGFloat = 34
    private(set) var memo: TaskMemo, when = "", state: TaskMemoState?
    let style: TaskStyle
    var onOpen: () -> Void = {}, onDelete: () -> Void = {}, onComplete: () -> Void = {}
    private(set) var checkbox: TaskButton?
    private lazy var feedback = ControlFeedback(self, scales: false)
    /// In place of when it is.
    private var trouble: String? {
        switch state {
        case nil, .saving: nil
        case .waiting: "pendiente"
        case .refused: "no se guardó"
        }
    }

    init(_ memo: TaskMemo, when: String, style: TaskStyle) {
        self.memo = memo; self.style = style
        super.init(frame: .zero)
        // With a circle inside it is a group, as a task's row.
        setAccessibilityElement(true); setAccessibilityRole(memo.yearly ? .button : .group)
        _ = feedback
        if !memo.yearly {
            let box = TaskButton(.checkbox(done: false, small: false), label: "", style: style) { [weak self] in self?.complete() }
            box.frame = NSRect(x: TaskRowView.leading - 4, y: (Self.height - TaskRowView.circle - 8) / 2, width: TaskRowView.circle + 8, height: TaskRowView.circle + 8)
            addSubview(box); checkbox = box
        }
        show(memo, when: when, nil)
    }
    /// The circle is only what the composition says of the write: nothing here marks or opens it.
    func show(_ memo: TaskMemo, when: String, _ state: TaskMemoState?) {
        let done = asked, first = self.when.isEmpty
        guard first || memo != self.memo || when != self.when || state != self.state else { return }
        self.memo = memo; self.when = when; self.state = state
        if let checkbox, first || asked != done {
            checkbox.kind = .checkbox(done: asked, small: false)
            if asked, !first { Motion.reveal(checkbox, rise: 0, scale: 0.6, spring: .snappy) }
        }
        checkbox?.setAccessibilityLabel("Completar «\(memo.title)»")
        let said: String? = switch state { case nil, .saving: nil; case .waiting: "Pendiente de guardar"; case let .refused(reason): reason }
        toolTip = [memo.title, said].compactMap { $0 }.joined(separator: "\n")
        setAccessibilityLabel([memo.title, when, said].compactMap { $0 }.joined(separator: ", ")); needsDisplay = true
    }
    /// Asked for and not refused.
    private var asked: Bool { state == .saving || state == .waiting }
    private func complete() { if checkbox != nil, !asked { onComplete() } }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    func pointerCursor(at point: NSPoint) -> NSCursor? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: TaskRowView.radius)
        style.hover.withAlphaComponent(feedback.amount).setFill(); shape.fill()
        let near = memo.daysLeft <= 3, font = style.font(13, near ? .semibold : .regular), words = trouble ?? when, width = style.width(words, font)
        let color = state == .waiting ? style.muted : trouble != nil || memo.daysLeft < 0 ? style.overdue : near ? style.dueToday : style.muted
        style.line(words, x: bounds.width - TaskRowView.trailing - width, top: 0, width: width, height: bounds.height, font: font, color: color)
        if memo.yearly, let gift = NSImage(systemSymbolName: TaskRepeat.isBirthday(memo.title) ? "gift" : "bell", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular).applying(.init(paletteColors: [style.muted]))) {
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
