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
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    var invoke: (() -> Void)?
    var primary = false
    var capsule = false
    var selected = false { didSet { setAccessibilityValue(selected) } }
    var externalSelection = false
    var emphasized = false
    var dark = false
    var textSize: CGFloat = 11
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    init(_ title: String, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        invoke = action
        target = self
        self.action = #selector(invokeAction)
        isBordered = false
        focusRingType = .none
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    @objc func invokeAction() { invoke?() }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if primary && isHighlighted && isEnabled && !reduceMotion() {
            let press = NSAffineTransform()
            press.translateX(by: bounds.width * 0.01, yBy: bounds.height * 0.01 + 1)
            press.scale(by: 0.98)
            press.concat()
        }
        let inset: CGFloat = 0.5
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if primary || capsule || (selected && !externalSelection) {
            let top: CGFloat = primary ? (dark ? 0.98 : 0.16) : selected ? (dark ? 0.282 : 1) : (dark ? 0.188 : 1)
            let bottom: CGFloat = primary ? (dark ? 0.94 : 0.125) : selected ? (dark ? 0.208 : 0.953) : (dark ? 0.141 : 0.94)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.14 : 0.04)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 3
            shadow.set()
            NSGradient(starting: SessionStyle.color(top), ending: SessionStyle.color(bottom))!.draw(in: path, angle: 90)
            NSGraphicsContext.restoreGraphicsState()
            SessionStyle.color(dark ? 0.4 : 1).withAlphaComponent(dark ? 0.2 : 0.7).setStroke()
            path.stroke()
        }
        if isHighlighted && isEnabled && !externalSelection {
            SessionStyle.color(dark ? 1 : 0).withAlphaComponent(0.10).setFill()
            path.fill()
        }
        let foreground: CGFloat = primary ? (dark ? 0.067 : 0.98) : selected || emphasized ? (dark ? 0.929 : 0.086) : (dark ? 0.667 : 0.38)
        let size: CGFloat = primary ? 13 : textSize
        let planned = primary && title.hasPrefix("Empezar bloque")
        SessionStyle.text(primary ? String(title.components(separatedBy: "    ").first ?? title) : title, in: NSRect(x: planned ? -12 : 0, y: (bounds.height - size * 1.3) / 2,
            width: primary ? bounds.width - 38 : bounds.width, height: size * 1.5), size: size, color: SessionStyle.color(foreground),
            weight: primary ? .semibold : selected ? .medium : .regular, centered: true)
        if primary {
            SessionStyle.text("⌘ ↵", in: NSRect(x: bounds.midX + (planned ? 40 : 13), y: (bounds.height - 17) / 2,
                width: 45, height: 20), size: 11, color: SessionStyle.color(dark ? 0.42 : 0.53), centered: true)
        }
        if window?.firstResponder === self {
            SessionStyle.color(foreground).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }
}
