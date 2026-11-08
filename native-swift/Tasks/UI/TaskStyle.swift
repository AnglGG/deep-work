import AppKit

/// The only place with colour values in this module (tests reject literals elsewhere). Monochrome as DESIGN.md;
/// the origin dots are the one coloured signal and always sit next to the origin's name.
final class TaskStyle {
    var dark: Bool
    init(dark: Bool) { self.dark = dark }

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
    var foreground: NSColor { Self.rgb(dark ? 0xEDEDED : 0x161616) }
    var background: NSColor { Self.rgb(dark ? 0x111111 : 0xFAFAFA) }
    var muted: NSColor { Self.rgb(dark ? 0xAAAAAA : 0x616161) }
    var line: NSColor { Self.rgb(dark ? 0x333333 : 0xE6E6E6) }
    var soft: NSColor { Self.rgb(dark ? 0x1D1D1D : 0xEFEFEF) }
    /// Checkbox ring and other borders that carry information (≥ 3:1 on background and soft).
    var control: NSColor { Self.rgb(dark ? 0x8C8C8C : 0x7A7A7A) }
    var danger: NSColor { Self.rgb(dark ? 0xF2A49C : 0xA8231A) }

    func origin(_ origin: TaskOrigin) -> NSColor {
        switch origin {
        case .todoist: return Self.rgb(dark ? 0xF0786C : 0xD1453B)
        case let .notion(workspace, _):
            let palette: [UInt32] = dark ? [0x9D93F0, 0x4FC08D, 0x5AB4E8] : [0x6A5BD6, 0x1E8A5A, 0x1F77B4]
            if TaskText.isPersonal(workspace) { return Self.rgb(palette[0]) }
            if workspace.lowercased() == "budgy" { return Self.rgb(palette[1]) }
            return Self.rgb(palette[2])
        }
    }

    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { NSFont.systemFont(ofSize: size, weight: weight) }
    func digits(_ size: CGFloat) -> NSFont { NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular) }

    func attributes(_ font: NSFont, _ color: NSColor, alignment: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail; paragraph.alignment = alignment
        return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
    }
    func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
    func draw(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: attributes(font, color, alignment: alignment))
    }

    static func luminance(_ color: NSColor) -> CGFloat {
        let c = color.usingColorSpace(.sRGB)!
        func channel(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
    }
    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Borderless button drawn with the column's tokens. Kinds keep the drawing in one place.
final class TaskButton: NSButton {
    enum Kind { case checkbox(done: Bool, small: Bool), play, text(prominent: Bool), tab(selected: Bool) }
    var kind: Kind { didSet { needsDisplay = true; syncAccessibility() } }
    var style: TaskStyle
    var handler: () -> Void
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }

    init(_ kind: Kind, title: String = "", label: String, style: TaskStyle, action: @escaping () -> Void) {
        self.kind = kind; self.style = style; handler = action
        super.init(frame: .zero)
        self.title = title; isBordered = false; focusRingType = .none; target = self; self.action = #selector(invoke)
        setAccessibilityLabel(label); syncAccessibility()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }

    private func syncAccessibility() {
        switch kind {
        case let .checkbox(done, _): setAccessibilityRole(.checkBox); setAccessibilityValue(done ? 1 : 0)
        case let .tab(selected): setAccessibilityRole(.radioButton); setAccessibilityValue(selected ? 1 : 0)
        default: setAccessibilityRole(.button)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let focused = window?.firstResponder === self
        switch kind {
        case let .checkbox(done, small):
            let size: CGFloat = small ? 14 : 16
            let circle = NSRect(x: (bounds.width - size) / 2, y: (bounds.height - size) / 2, width: size, height: size)
            let path = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75))
            if done {
                style.muted.setFill(); NSBezierPath(ovalIn: circle).fill()
                let check = NSBezierPath(); check.lineWidth = 1.6; check.lineCapStyle = .round; check.lineJoinStyle = .round
                let (x, y, s) = (circle.minX, circle.minY, size)
                check.move(to: NSPoint(x: x + s * 0.28, y: y + s * 0.52))
                check.line(to: NSPoint(x: x + s * 0.44, y: y + s * (isFlipped ? 0.68 : 0.34)))
                check.line(to: NSPoint(x: x + s * 0.73, y: y + s * (isFlipped ? 0.33 : 0.70)))
                style.background.setStroke(); check.stroke()
            } else {
                if isHighlighted { style.soft.setFill(); path.fill() }
                path.lineWidth = 1.5; style.control.setStroke(); path.stroke()
            }
        case .play:
            let circle = bounds.insetBy(dx: 1, dy: 1)
            (isHighlighted ? style.foreground : style.soft).setFill(); NSBezierPath(ovalIn: circle).fill()
            style.control.setStroke(); let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 0.5, dy: 0.5)); ring.lineWidth = 1; ring.stroke()
            let triangle = NSBezierPath(), c = NSPoint(x: bounds.midX + 1, y: bounds.midY), r: CGFloat = 5
            triangle.move(to: NSPoint(x: c.x - r * 0.75, y: c.y - r)); triangle.line(to: NSPoint(x: c.x + r, y: c.y))
            triangle.line(to: NSPoint(x: c.x - r * 0.75, y: c.y + r)); triangle.close()
            (isHighlighted ? style.background : style.foreground).setFill(); triangle.fill()
        case let .text(prominent):
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
            if isHighlighted { style.soft.setFill(); shape.fill() }
            if prominent { style.control.setStroke(); shape.lineWidth = 1; shape.stroke() }
            style.draw(title, in: NSRect(x: 6, y: (bounds.height - 15) / 2, width: bounds.width - 12, height: 16),
                       font: style.font(11, .medium), color: prominent ? style.foreground : style.muted, alignment: .center)
        case let .tab(selected):
            if selected { style.soft.setFill(); NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill() }
            style.draw(title, in: NSRect(x: 8, y: (bounds.height - 17) / 2, width: bounds.width - 16, height: 18),
                       font: style.font(12, selected ? .semibold : .regular), color: selected ? style.foreground : style.muted, alignment: .center)
        }
        if focused {
            style.foreground.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: min(bounds.height / 2, 8), yRadius: min(bounds.height / 2, 8))
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}
