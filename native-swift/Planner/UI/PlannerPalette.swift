import AppKit

/// The only place with colour values in PlannerUI (a check rejects literals elsewhere). sRGB, as the main
/// window draws in Display P3. Plan = outline, real = fill.
struct PlannerPalette {
    var dark: Bool
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF)/255, green: CGFloat(hex >> 8 & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
    var background: NSColor { Self.rgb(dark ? 0x111111 : 0xFAFAFA) }
    var panel: NSColor { Self.rgb(dark ? 0x171717 : 0xF4F4F4) }
    var foreground: NSColor { Self.rgb(dark ? 0xEDEDED : 0x161616) }
    var muted: NSColor { Self.rgb(dark ? 0xAAAAAA : 0x616161) }
    /// Hour lines and separators: decorative, not informative.
    var line: NSColor { Self.rgb(dark ? 0x2A2A2A : 0xE6E6E6) }
    var soft: NSColor { Self.rgb(dark ? 0x222222 : 0xECECEC) }
    var hover: NSColor { Self.rgb(dark ? 0xFFFFFF : 0x000000, 0.06) }
    var clear: NSColor { NSColor.clear }

    static let deep = rgb(0x6F86E3), shallow = rgb(0xAD8638), event = rgb(0x8C8C88)
    func outline(_ depth: PlannerDepth) -> NSColor { depth == .deep ? Self.deep : Self.shallow }
    func fill(_ depth: PlannerDepth) -> NSColor { outline(depth).withAlphaComponent(dark ? 0.40 : 0.30) }
    var event: NSColor { Self.event }
    var routine: NSColor { Self.rgb(dark ? 0x7A7A7A : 0x5E5E5E) }
    /// A done routine: neutral fill.
    var routineDone: NSColor { Self.rgb(dark ? 0x262626 : 0xE6E6E6) }
    /// iPhone hatching, drawn over the fill or alone.
    var hatch: NSColor { foreground.withAlphaComponent(0.62) }
    var now: NSColor { foreground }
    /// Neutral project bars of the review panel.
    var bar: NSColor { foreground.withAlphaComponent(dark ? 0.55 : 0.6) }
    var riskBackground: NSColor { Self.rgb(dark ? 0x2A2418 : 0xF7EEDB) }
}
