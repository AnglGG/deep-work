import AppKit

/// The only place with colour values in PlannerUI (a check rejects literals elsewhere): the shared tokens and «el color
/// es la hora» (`DayColor`). Plan = outline, real = fill, both in the sky's colour at their hour.
struct PlannerPalette {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(hex, alpha) }
    static func color(_ value: DayRGB, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(value.red), green: CGFloat(value.green), blue: CGFloat(value.blue), alpha: alpha)
    }
    /// The sky at an hour (11.7 = 11:42).
    static func sky(_ hour: Double, _ alpha: CGFloat = 1) -> NSColor { color(DayColor.at(hour: hour), alpha) }
    /// The ink that reads on that hour's fill: black or white, never under 4.5:1.
    static func ink(on hour: Double, strength: CGFloat = 1) -> NSColor {
        let c = DayColor.at(hour: hour), k = Double(strength)
        return DayRGB(red: c.red * k, green: c.green * k, blue: c.blue * k).wantsBlackText ? Theme.black : Theme.white
    }
    /// How much of its colour what is done keeps.
    static let behind: CGFloat = 0.55
    /// A planned block's title: its hour's colour, lightened at night.
    static func planned(_ hour: Double) -> NSColor { color(DayColor.title(hour: hour)) }
    /// Fills `path` with the sky from `from` (its top) to `to` (its bottom), over `rect` in a flipped view.
    static func fillSky(_ path: NSBezierPath, in rect: NSRect, from: Double, to: Double, strength: CGFloat = 1) {
        guard rect.height > 0, !path.isEmpty else { return }
        let k = Double(strength), colors = DayColor.gradient(from: from, to: to, steps: 9).map { color(DayRGB(red: $0.red * k, green: $0.green * k, blue: $0.blue * k)) }
        NSGraphicsContext.saveGraphicsState(); path.addClip()
        NSGradient(colors: colors)?.draw(from: NSPoint(x: rect.minX, y: rect.minY), to: NSPoint(x: rect.minX, y: rect.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
    /// The quiet highlight along the top edge of a sky fill.
    static func highlight(_ rect: NSRect, _ radii: PlannerCorners) {
        NSGraphicsContext.saveGraphicsState()
        radii.path(rect).addClip()
        let edge = NSBezierPath(rect: rect.insetBy(dx: -2, dy: -2)); edge.append(radii.path(rect.offsetBy(dx: 0, dy: 1)))
        edge.windingRule = .evenOdd; Theme.white.withAlphaComponent(0.28).setFill(); edge.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    var soft: NSColor { Theme.soft }
    /// A plan with something still to be done, and its words.
    var asks: NSColor { Theme.warnText }
    var onAsks: NSColor { Theme.black }
    var runningGround: NSColor { Theme.running }
    var gap: NSColor { Theme.gap }
    var unmeasured: NSColor { Theme.unmeasured }
    /// The quiet pills on the running block (+15 min, Pausar) and the bright one (Terminar).
    var pill: NSColor { Theme.night(0x2E2E31, high: 0x48484A) }
    var background: NSColor { Theme.surface }
    /// What is planned, before any work: its hour's colour, barely.
    func planned(at hour: Double) -> NSColor { background.blended(withFraction: 0.16, of: Self.sky(hour)) ?? background }
    /// Today's column in the week.
    var today: NSColor { Theme.text.withAlphaComponent(0.05) }
    var foreground: NSColor { Theme.text }
    /// Text on a `foreground` fill (the hover ▶, the control's selected segment).
    var onForeground: NSColor { Theme.onPrimary }
    var muted: NSColor { Theme.text2 }
    /// Hour lines.
    var line: NSColor { Theme.grid }
    /// Column and header separators.
    var separator: NSColor { Theme.hair }
    var now: NSColor { Theme.now }
    /// An event or write that needs a look: failed, stale or a clash.
    var warning: NSColor { Theme.error }
    /// The block's start control: the prototype's ink disc with a black glyph.
    var startFill: NSColor { Theme.primary }
    var startGlyph: NSColor { Theme.onPrimary }
    /// Deadline flags: amber outline and ground when the task is at risk, a neutral 3:1 outline otherwise.
    var riskBackground: NSColor { Theme.warnBackground }
    var deadlineRiskLine: NSColor { Theme.warnText }
    var deadlineLine: NSColor { Theme.event }
    /// Guest discs of BloquePopover and BloqueEditor, picked by the guest's address.
    static let avatars = [rgb(0x5B6B8C), rgb(0x8C6A5B), rgb(0x6B8C5B), rgb(0x7A5B8C), rgb(0x5B8C86), rgb(0x8C5B6E)]
    static func avatar(_ key: String) -> NSColor { avatars[Int(key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }) % avatars.count] }
}

/// A box whose top and bottom corners differ: a worked stretch keeps the block's corners outside and small ones at a
/// pause, and none at the level of the block in progress.
struct PlannerCorners: Equatable {
    var top: CGFloat, bottom: CGFloat
    func path(_ rect: NSRect) -> NSBezierPath {
        let limit = min(rect.width, rect.height) / 2, a = max(0, min(top, limit)), b = max(0, min(bottom, limit))
        if a == b { return a == 0 ? NSBezierPath(rect: rect) : NSBezierPath(continuousRect: rect, radius: a) }
        // Flipped view: minY is the top.
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX + a, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX - a, y: rect.minY))
        path.appendArc(from: NSPoint(x: rect.maxX, y: rect.minY), to: NSPoint(x: rect.maxX, y: rect.minY + a), radius: a)
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - b))
        path.appendArc(from: NSPoint(x: rect.maxX, y: rect.maxY), to: NSPoint(x: rect.maxX - b, y: rect.maxY), radius: b)
        path.line(to: NSPoint(x: rect.minX + b, y: rect.maxY))
        path.appendArc(from: NSPoint(x: rect.minX, y: rect.maxY), to: NSPoint(x: rect.minX, y: rect.maxY - b), radius: b)
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + a))
        path.appendArc(from: NSPoint(x: rect.minX, y: rect.minY), to: NSPoint(x: rect.minX + a, y: rect.minY), radius: a)
        path.close()
        return path
    }
}
