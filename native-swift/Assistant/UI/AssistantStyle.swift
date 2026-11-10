import AppKit

/// The only colour table of the Claude panel: the v2 theme tokens (tokens.css, light and dark) through MotionSystem's
/// `Theme`, so every colour follows the window's appearance.
enum AssistantStyle {
    static func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(value, alpha) }

    static let foreground = Theme.text
    /// The panel (`--aside`).
    static let background = Theme.assistantSurface
    /// Controls: chips, «Descartar», the message field (`--control`).
    static let white = Theme.control
    /// Text on the ink fill (bubbles, «Enviar», a ticked box's mark).
    static let onPrimary = Theme.onPrimary
    /// Ink fill: Ángel's bubbles, primary buttons, ticked boxes (`--primary`).
    static let primary = Theme.primary
    static let muted = Theme.text2
    /// The field's placeholder (`--muted`).
    static let placeholder = Theme.muted
    /// Suggestion chips' text.
    static let chip = Theme.text3
    static let line = Theme.line
    /// The message field's border.
    static let field = Theme.lineStrong
    /// The header's bottom line (`--hair`).
    static let hair = Theme.hair
    /// Separator between proposal rows.
    static let separator = Theme.grid
    static let soft = Theme.hover
    /// The proposal box's fill (`--surface`).
    static let surface = Theme.surface
    /// Dashed outline of a proposal: informative border, ≥ 3:1 on its fill.
    static let proposal = Theme.text2
    /// «vence hoy», «atrasada», «necesita …» under a proposal.
    static let badge = Theme.warnText
    static let link = Theme.accent
    static let error = Theme.error
    static let shadow = Theme.color(0x000000, 0x000000, alpha: 0.05, darkAlpha: 0.3)
    static let google = Theme.color(0x1F77B4, 0x5AA5E0)
    /// The unticked box's outline.
    static let checkOutline = Theme.color(0x767676, 0x8C8C88)

    /// Dot colour of a task origin, by the name the origin shows in text.
    static func origin(_ source: String) -> NSColor {
        switch source {
        case "Todoist": return hex(0xDB4C3F)
        case "Notion Budgy": return hex(0x2E9E6B)
        case let name where name.hasPrefix("Notion"): return Theme.color(0x37352F, 0xCFCFCB)
        default: return muted
        }
    }

    static func font(_ size: CGFloat = 12, _ weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }
    static let mono = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    /// Minimum hit height of every control.
    static let control: CGFloat = 28

    /// Text in a CSS line box of `lineHeight`, glyphs centred in it; `**bold**` runs are semibold.
    static func paragraph(_ text: String, size: CGFloat, lineHeight: CGFloat, color: NSColor = foreground,
                          weight: NSFont.Weight = .regular, alignment: NSTextAlignment = .left) -> NSAttributedString {
        let font = font(size, weight)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight; style.maximumLineHeight = lineHeight; style.alignment = alignment
        style.lineBreakMode = .byWordWrapping
        let natural = font.ascender - font.descender
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style,
                                                         .baselineOffset: (lineHeight - natural) / 2 + font.descender * 0]
        let result = NSMutableAttributedString()
        for (index, part) in text.components(separatedBy: "**").enumerated() {
            var run = attributes
            if index % 2 == 1 { run[.font] = AssistantStyle.font(size, .semibold) }
            result.append(NSAttributedString(string: part, attributes: run))
        }
        return result
    }
    /// The text without its `**` marks (what VoiceOver reads).
    static func plain(_ text: String) -> String { text.replacingOccurrences(of: "**", with: "") }
}
