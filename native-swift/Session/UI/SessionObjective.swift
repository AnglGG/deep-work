import AppKit

final class SessionObjectiveCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let height = font?.boundingRectForFont.height ?? 17
        return NSRect(x: rect.minX + 12, y: rect.minY + (rect.height - height) / 2,
                      width: rect.width - 24, height: height)
    }

    override func edit(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: view, editor: editor, delegate: delegate, event: event)
    }
    override func select(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: view, editor: editor, delegate: delegate, start: start, length: length)
    }
}
final class SessionObjective: NSTextField, NSTextFieldDelegate {
    var dark = false
    init() {
        super.init(frame: .zero)
        cell = SessionObjectiveCell(textCell: "")
        isEditable = true; isSelectable = true
        delegate = self
        cell?.usesSingleLineMode = true; cell?.isScrollable = true
        lineBreakMode = .byTruncatingTail
        drawsBackground = false
        alignment = .left
        isBezeled = false
        focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        if !isEnabled {
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
            (stringValue as NSString).draw(in: bounds.insetBy(dx: 12, dy: 7), withAttributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: SessionStyle.color(dark ? 0.929 : 0.086),
                .paragraphStyle: paragraph])
            return
        }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        SessionStyle.color(dark ? 0.114 : 0.937).setFill()
        path.fill()
        SessionStyle.color(dark ? 0.2 : 0.902).setStroke()
        path.stroke()
        if let editor = currentEditor(), window?.firstResponder === editor {
            SessionStyle.color(dark ? 0.72 : 0.3).setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
            focus.lineWidth = 1.5; focus.stroke()
        }
        super.draw(dirtyRect)
    }
    func controlTextDidBeginEditing(_ notification: Notification) {
        if let editor = currentEditor() as? NSTextView {
            editor.selectedTextAttributes = [.backgroundColor: SessionStyle.color(dark ? 0.38 : 0.75),
                                             .foregroundColor: SessionStyle.color(dark ? 1 : 0)]
        }
        needsDisplay = true
    }
    func controlTextDidEndEditing(_ notification: Notification) { needsDisplay = true }
}
