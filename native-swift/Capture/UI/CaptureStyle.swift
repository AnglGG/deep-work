import AppKit

/// The panel's colours, all from the editors' kit (`EditorTokens`), resolved for one appearance so rows and labels
/// draw them as plain colours and contrast can be measured. Views read colours from here, never literals.
struct CaptureStyle {
    let dark: Bool

    private func resolved(_ color: NSColor) -> NSColor {
        var value = color
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { value = color.usingColorSpace(.sRGB) ?? color }
        return value
    }
    /// A translucent token laid over the card, as it is seen.
    private func overCard(_ color: NSColor) -> NSColor {
        let top = resolved(color), base = background
        let a = top.alphaComponent
        return NSColor(srgbRed: top.redComponent * a + base.redComponent * (1 - a), green: top.greenComponent * a + base.greenComponent * (1 - a),
                       blue: top.blueComponent * a + base.blueComponent * (1 - a), alpha: 1)
    }

    /// The card.
    var background: NSColor { resolved(EditorTokens.card) }
    var foreground: NSColor { resolved(EditorTokens.ink) }
    var muted: NSColor { resolved(EditorTokens.muted) }
    /// Placeholder and hints.
    var faint: NSColor { resolved(EditorTokens.faint) }
    /// Dividers between the card's parts; decorative.
    var line: NSColor { overCard(EditorTokens.field) }
    /// A selected row's fill: the kit's field fill as seen on the card.
    var soft: NSColor { overCard(EditorTokens.field) }
    /// Selected-row border: the kit's accent (≥ 3:1 on the card).
    var selection: NSColor { resolved(EditorTokens.accent) }
    /// The stand-in square of a project without a logo image.
    var logoFill: NSColor { resolved(EditorTokens.muted) }

    static let fieldFont = NSFont.systemFont(ofSize: 20, weight: .semibold)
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
