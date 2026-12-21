import AppKit

/// The panel's only colour tokens. Views read colours from here, never literals. Values follow the editors' card
/// (DESIGN.md «Editores relajados»: white / charcoal card, warm ink, one blue accent, Todoist-like priority flags);
/// provisional until the shared editor kit lands in MotionSystem.
struct CaptureStyle {
    let dark: Bool
    static func gray(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value / 255, green: value / 255, blue: value / 255, alpha: 1) }
    static func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }
    /// The card.
    var background: NSColor { dark ? Self.hex(0x1C1C1C) : Self.hex(0xFFFFFF) }
    var foreground: NSColor { dark ? Self.hex(0xF1EFEA) : Self.hex(0x1B1B1A) }
    var muted: NSColor { dark ? Self.hex(0xA39F98) : Self.hex(0x6E6A63) }
    /// Placeholder and hints; ≥ 4.5:1 on the card and on `soft`.
    var faint: NSColor { dark ? Self.hex(0xA9A59E) : Self.hex(0x67625B) }
    /// Card edge and dividers; decorative.
    var line: NSColor { dark ? Self.hex(0xFFFFFF, 0.08) : Self.hex(0x1B1B1A, 0.08) }
    /// Chip and selected-row fill (opaque, so contrast is measurable).
    var soft: NSColor { dark ? Self.hex(0x2A2A29) : Self.hex(0xF3F2F0) }
    /// Selected-row border: informative, ≥ 3:1 against the card.
    var selection: NSColor { Self.gray(dark ? 120 : 140) }
    /// «Guardar» and focus.
    var accent: NSColor { dark ? Self.hex(0x5B8EF5) : Self.hex(0x2F6FEB) }
    var onAccent: NSColor { dark ? Self.hex(0x0E1420) : Self.hex(0xFFFFFF) }
    /// A logo's stand-in square when the project has no image.
    var logoFill: NSColor { dark ? Self.hex(0x4A4844) : Self.hex(0x8F8A82) }
    var onLogo: NSColor { Self.hex(0xFFFFFF) }
    /// Priority 1–3 flags (4: none, drawn outlined in `faint`).
    func priority(_ value: Int) -> NSColor {
        switch value {
        case 1: dark ? Self.hex(0xFF7066) : Self.hex(0xD1453B)
        case 2: dark ? Self.hex(0xFF9A14) : Self.hex(0xC97400)
        case 3: dark ? Self.hex(0x5297FF) : Self.hex(0x246FE0)
        default: faint
        }
    }

    static let fieldFont = NSFont.systemFont(ofSize: 20, weight: .semibold)
    static let rowFont = NSFont.systemFont(ofSize: 13)
    static let detailFont = NSFont.systemFont(ofSize: 11.5)
    static let chipFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    static let controlFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let buttonFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let cardRadius: CGFloat = 28
    /// Secondary text inside a system menu, which follows the menu's own appearance.
    static let menuSecondary = NSColor.secondaryLabelColor

    func draw(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail; paragraph.alignment = alignment
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }

    static func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }

    // MARK: Icons

    /// A project's logo, clipped to a rounded square; its initial on `logoFill` when there is no image.
    func logo(_ image: NSImage?, name: String, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect, xRadius: size * 0.3, yRadius: size * 0.3)
            if let image {
                NSGraphicsContext.saveGraphicsState(); shape.addClip()
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
                NSGraphicsContext.restoreGraphicsState()
            } else {
                self.logoFill.setFill(); shape.fill()
                let initial = name == "" ? "·" : String(name.prefix(1)).uppercased()
                let font = NSFont.systemFont(ofSize: size * 0.5, weight: .bold)
                let height = font.ascender - font.descender
                self.draw(initial, in: NSRect(x: 0, y: (size - height) / 2, width: size, height: height), font: font, color: self.onLogo, alignment: .center)
            }
            return true
        }
    }

    /// A priority flag: filled in its colour for 1–3, outlined for none.
    func flag(_ value: Int, size: CGFloat = 14) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let s = rect.width / 14
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2.5 * s, y: 13 * s)); path.line(to: NSPoint(x: 2.5 * s, y: 1.5 * s))
            path.line(to: NSPoint(x: 11 * s, y: 1.5 * s)); path.line(to: NSPoint(x: 9 * s, y: 4.8 * s))
            path.line(to: NSPoint(x: 11 * s, y: 8.1 * s)); path.line(to: NSPoint(x: 2.5 * s, y: 8.1 * s))
            path.lineWidth = 1.5 * s; path.lineJoinStyle = .round; path.lineCapStyle = .round
            let color = self.priority(value)
            if (1...3).contains(value) { color.setFill(); path.fill() }
            color.setStroke(); path.stroke()
            return true
        }
    }
}
