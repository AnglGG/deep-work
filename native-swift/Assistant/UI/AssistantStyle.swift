import AppKit

/// The only colour table of the assistant panel: the approved mockups' hex values (Planificar, Cierre, AIComposer,
/// ProposalList). The organizer is always light.
enum AssistantStyle {
    static func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 0xff) / 255, green: CGFloat(value >> 8 & 0xff) / 255,
                blue: CGFloat(value & 0xff) / 255, alpha: alpha)
    }

    static let foreground = hex(0x18181A)
    /// The panel (aside and the Cierre conversation).
    static let background = hex(0xFBFBFA)
    static let white = hex(0xFFFFFF)
    static let muted = hex(0x62625E)
    /// Suggestion chips' text.
    static let chip = hex(0x3D3D3A)
    static let line = hex(0xE6E6E2)
    /// The message field's border.
    static let field = hex(0xDADAD6)
    /// Separator between proposal rows.
    static let separator = hex(0xF1F1EE)
    static let soft = hex(0xF6F6F4)
    /// Dashed outline of a proposal: informative border, ≥ 3:1 on white.
    static let proposal = hex(0x62625E)
    /// «vence hoy», «atrasada», «necesita …» under a proposal.
    static let badge = hex(0x9A5F0E)
    static let link = hex(0x2F4FD8)
    static let error = hex(0xA8231A)
    static let shadow = hex(0x000000, 0.05)
    static let google = hex(0x1F77B4)

    /// Dot colour of a task origin, by the name the origin shows in text.
    static func origin(_ source: String) -> NSColor {
        switch source {
        case "Todoist": return hex(0xDB4C3F)
        case "Notion Budgy": return hex(0x2E9E6B)
        case let name where name.hasPrefix("Notion"): return hex(0x37352F)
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
