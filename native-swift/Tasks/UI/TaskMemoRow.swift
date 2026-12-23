import AppKit

/// One line of «Que no se te olvide»: what, and how far it is. A click opens it in its origin; it can be deleted from its menu.
final class TaskMemoRow: NSView, PointerCursor {
    static let height: CGFloat = 34
    let memo: TaskMemo, when: String, style: TaskStyle
    var onOpen: () -> Void = {}, onDelete: () -> Void = {}
    private lazy var feedback = ControlFeedback(self, scales: false)

    init(_ memo: TaskMemo, when: String, style: TaskStyle) {
        self.memo = memo; self.when = when; self.style = style
        super.init(frame: .zero)
        toolTip = memo.title
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(memo.title + ", " + when)
        _ = feedback
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    func pointerCursor(at point: NSPoint) -> NSCursor? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: TaskRowView.radius)
        style.hover.withAlphaComponent(feedback.amount).setFill(); shape.fill()
        let near = memo.daysLeft <= 3, font = style.font(13, near ? .semibold : .regular), width = style.width(when, font)
        let color = memo.daysLeft < 0 ? style.overdue : near ? style.dueToday : style.muted
        style.line(when, x: bounds.width - TaskRowView.trailing - width, top: 0, width: width, height: bounds.height, font: font, color: color)
        style.line(memo.title, x: TaskRowView.leading, top: 0, width: bounds.width - TaskRowView.leading - TaskRowView.trailing - width - 12, height: bounds.height,
                   font: TaskRowView.titleFont, color: style.foreground)
        if window?.firstResponder === self { KeyboardFocus.outline(bounds, radius: TaskRowView.radius) }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(); menu.autoenablesItems = false
        menu.addItem(TaskMenuAction(title: "Abrir", keyEquivalent: "", run: onOpen)); menu.addItem(TaskMenuAction(title: "Eliminar", keyEquivalent: "", run: onDelete))
        return menu
    }
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen() } }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode { case 36, 76, 49: onOpen(); case 51, 117: onDelete(); default: super.keyDown(with: event) }
    }
    override func accessibilityPerformPress() -> Bool { onOpen(); return true }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [NSAccessibilityCustomAction(name: "Eliminar") { [weak self] in self?.onDelete(); return true }]
    }
}
