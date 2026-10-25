import AppKit

private final class SessionNoteCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect { rect.insetBy(dx: 10, dy: 9) }
}
final class SessionNote: NSTextField, NSTextFieldDelegate {
    var dark = false
    init() {
        super.init(frame: .zero)
        cell = SessionNoteCell(textCell: "")
        isEditable = true; isSelectable = true
        font = .systemFont(ofSize: 13)
        isBezeled = false
        drawsBackground = false
        cell?.wraps = true
        cell?.isScrollable = false
        cell?.usesSingleLineMode = false
        delegate = self
        placeholderString = "¿Qué has conseguido? (opcional)"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        SessionStyle.color(dark ? 0.114 : 0.937).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        super.draw(dirtyRect)
    }
    func controlTextDidChange(_ notification: Notification) {
        if stringValue.count > 500 { stringValue = String(stringValue.prefix(500)) }
    }
}
