import AppKit

/// The only place with colour values in PlannerUI (a check rejects literals elsewhere). sRGB, as the main
/// window draws in Display P3. The organizer is always light: these are the approved mockup's hex values.
/// Plan = outline, real = fill.
struct PlannerPalette {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF)/255, green: CGFloat(hex >> 8 & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
    var background: NSColor { Self.rgb(0xFFFFFF) }
    /// Today's column.
    var today: NSColor { Self.rgb(0xFCFCFB) }
    var panel: NSColor { Self.rgb(0xFBFBFA) }
    var foreground: NSColor { Self.rgb(0x18181A) }
    /// Event titles.
    var eventText: NSColor { Self.rgb(0x3D3D3A) }
    var muted: NSColor { Self.rgb(0x62625E) }
    /// Hour lines.
    var line: NSColor { Self.rgb(0xF1F1EE) }
    /// Column and header separators.
    var separator: NSColor { Self.rgb(0xEFEFEC) }
    var border: NSColor { Self.rgb(0xE6E6E2) }
    var soft: NSColor { Self.rgb(0xEBEBE8) }
    var hover: NSColor { Self.rgb(0x000000, 0.06) }
    var shadow: NSColor { Self.rgb(0x000000) }
    var clear: NSColor { NSColor.clear }

    static let deep = rgb(0x6F86E3), shallow = rgb(0xAD8638), event = rgb(0x8C8C88)
    func outline(_ depth: PlannerDepth) -> NSColor { depth == .deep ? Self.deep : Self.shallow }
    /// What really happened inside a block («relleno»).
    func fill(_ depth: PlannerDepth) -> NSColor { Self.rgb(depth == .deep ? 0xE3E9FF : 0xFCEBCF) }
    var event: NSColor { Self.event }
    var proposal: NSColor { Self.rgb(0x62625E) }
    /// The block being worked on now.
    var active: NSColor { Self.rgb(0x2F4FD8) }
    var activeShadow: NSColor { Self.rgb(0x2F4FD8) }
    var routine: NSColor { Self.rgb(0x8C8C88) }
    /// The open routine check's ring.
    var check: NSColor { Self.rgb(0x62625E) }
    /// A done routine: neutral fill.
    var routineDone: NSColor { Self.rgb(0xEDEDEA) }
    /// iPhone hatching over the grid and the legend swatch.
    var hatch: NSColor { Self.rgb(0x6B6B67, 0.28) }
    var hatchSwatch: NSColor { Self.rgb(0x6B6B67, 0.45) }
    var hatchBorder: NSColor { Self.rgb(0xDADAD6) }
    var now: NSColor { Self.rgb(0xE5484D) }
    /// Neutral project bars of the review panel.
    var bar: NSColor { foreground.withAlphaComponent(0.6) }
    var riskBackground: NSColor { Self.rgb(0xFFF6E6) }
}
