import AppKit

enum SessionStyle {
    static func color(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
    static func text(_ value: String, in rect: NSRect, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular,
                     centered: Bool = false) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = centered ? .center : .left
        (value as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color, .paragraphStyle: paragraph])
    }
}

final class SessionButton: NSButton {
    var invoke: (() -> Void)?
    var primary = false
    var capsule = false
    var selected = false
    var dark = false
    var textSize: CGFloat = 11
    init(_ title: String, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        invoke = action
        target = self
        self.action = #selector(invokeAction)
        isBordered = false
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    @objc func invokeAction() { invoke?() }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if primary || capsule || selected {
            let top: CGFloat = primary ? (dark ? 0.98 : 0.16) : (dark ? 0.188 : 1)
            let bottom: CGFloat = primary ? (dark ? 0.94 : 0.125) : (dark ? 0.141 : 0.94)
            NSGradient(starting: SessionStyle.color(top), ending: SessionStyle.color(bottom))!.draw(in: path, angle: 90)
        }
        let foreground: CGFloat = primary ? (dark ? 0.067 : 0.98) : selected ? (dark ? 0.929 : 0.086) : (dark ? 0.667 : 0.38)
        let size: CGFloat = primary ? 13 : textSize
        SessionStyle.text(title, in: NSRect(x: 0, y: (bounds.height - size * 1.3) / 2,
            width: bounds.width, height: size * 1.5), size: size, color: SessionStyle.color(foreground),
            weight: primary ? .semibold : selected ? .medium : .regular, centered: true)
        if window?.firstResponder === self {
            SessionStyle.color(foreground).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }
}
