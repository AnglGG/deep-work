import AppKit

final class SessionObjectiveCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let height = font?.boundingRectForFont.height ?? 17
        return NSRect(x: rect.minX + 12, y: rect.minY + (rect.height - height) / 2,
                      width: rect.width - 24, height: height)
    }

}
final class SessionObjective: NSTextField {
    var dark = false
    init() {
        super.init(frame: .zero)
        cell = SessionObjectiveCell(textCell: "")
        cell?.usesSingleLineMode = true; cell?.isScrollable = true
        lineBreakMode = .byTruncatingTail
        drawsBackground = false
        alignment = .left
        isBezeled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        SessionStyle.color(dark ? 0.114 : 0.937).setFill()
        path.fill()
        SessionStyle.color(dark ? 0.2 : 0.902).setStroke()
        path.stroke()
        super.draw(dirtyRect)
    }
}
