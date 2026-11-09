import AppKit

/// The panel's only colour tokens (sRGB greys, as DESIGN.md). Views read colours from here, never literals.
struct CaptureStyle {
    let dark: Bool
    static func gray(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value / 255, green: value / 255, blue: value / 255, alpha: 1) }
    var background: NSColor { Self.gray(dark ? 28 : 252) }
    var foreground: NSColor { Self.gray(dark ? 237 : 22) }
    var muted: NSColor { Self.gray(dark ? 170 : 97) }
    /// Panel edge and dividers; decorative.
    var line: NSColor { Self.gray(dark ? 58 : 228) }
    /// Chip and selected-row fill.
    var soft: NSColor { Self.gray(dark ? 44 : 240) }
    /// Selected-row border: the one accent border, informative, ≥ 3:1 against the background.
    var selection: NSColor { Self.gray(dark ? 120 : 140) }

    static let fieldFont = NSFont.systemFont(ofSize: 17)
    static let rowFont = NSFont.systemFont(ofSize: 13)
    static let detailFont = NSFont.systemFont(ofSize: 11.5)
    static let chipFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)

    func draw(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail; paragraph.alignment = alignment
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }

    static func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
}
