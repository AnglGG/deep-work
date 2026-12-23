import AppKit

/// The only place with colour values in this module (tests reject literals elsewhere): the shared tokens of
/// «Cielo» (`Theme`), always dark.
final class TaskStyle {
    init() {}

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(hex, alpha) }
    var foreground: NSColor { Theme.text }
    var background: NSColor { Theme.surface }
    /// Text and checks on a `foreground` fill.
    var onForeground: NSColor { Theme.onPrimary }
    var muted: NSColor { Theme.text2 }
    var line: NSColor { Theme.line }
    /// A row under the pointer.
    var hover: NSColor { Theme.soft }
    /// The soft fill behind «⋯» and ⇄, seen over a row under the pointer.
    var soft: NSColor { Theme.control }
    var active: NSColor { Theme.accent }
    /// «del viernes»: coral. «hoy»: amber (the colours of the approved prototype).
    var overdue: NSColor { Theme.night(0xFF8A6B) }
    var dueToday: NSColor { Theme.night(0xFFB158) }
    /// An open circle's outline (≥ 3:1).
    var control: NSColor { Theme.controlOutline }
    /// A done task's disc: it no longer matters, so it is quieter than an open one's title.
    var done: NSColor { Theme.night(0x636366) }
    var danger: NSColor { Theme.error }
    /// The colour of an hour of the day, as the calendar paints it (the night's lightened enough for text on black).
    func hour(_ hour: Double) -> NSColor {
        let c = DayColor.at(hour: min(20, hour)); return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
    func inkOnHour(_ hour: Double) -> NSColor { DayColor.at(hour: min(20, hour)).wantsBlackText ? Theme.black : Theme.white }
    func focus(_ path: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState(); path.addClip()
        path.lineWidth = 3; active.setStroke(); path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    func origin(_ origin: TaskOrigin) -> NSColor {
        switch origin {
        case .todoist: return Theme.night(0xE5675B)
        case .reminders: return Theme.night(0xFF9F0A)
        case let .notion(workspace, _):
            if TaskText.isPersonal(workspace) { return Theme.night(0xCFCFCB) }
            if workspace.lowercased() == "budgy" { return Theme.ok }
            return Theme.night(0x5AA5E0)
        }
    }

    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { NSFont.systemFont(ofSize: size, weight: weight) }
    func attributes(_ font: NSFont, _ color: NSColor, alignment: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail; paragraph.alignment = alignment
        return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
    }
    func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
    /// One line of text vertically centred in a CSS line box (`top`, `height`), cut with «…».
    func line(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
        let natural = font.ascender - font.descender + font.leading
        draw(text, in: NSRect(x: x, y: top + (height - natural) / 2, width: max(0, width), height: natural + 1), font: font, color: color, alignment: alignment)
    }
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
