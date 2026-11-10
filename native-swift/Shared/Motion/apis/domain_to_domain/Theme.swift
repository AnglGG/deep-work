import AppKit

/// The organizer's colour tokens (canvas-v2 `tokens.css`), each with its light and dark value. Dynamic colours:
/// they resolve against the drawing appearance (a view's `effectiveAppearance` inside `draw`), so a view that
/// draws with them follows the window's theme without storing it. sRGB, as the mockups.
public enum Theme {
    public static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF)/255, green: CGFloat(hex >> 8 & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
    /// One token: `light` under aqua, `dark` under darkAqua.
    public static func color(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> NSColor {
        let lightColor = rgb(light, alpha), darkColor = rgb(dark, darkAlpha ?? alpha)
        return NSColor(name: nil) { appearance in isDark(appearance) ? darkColor : lightColor }
    }
    public static func isDark(_ appearance: NSAppearance) -> Bool { appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    /// The drawing appearance right now (inside `draw`, the view's).
    public static var drawingDark: Bool { isDark(NSAppearance.currentDrawing()) }
    /// Resolves a dynamic colour for a layer or a CGColor under `appearance`.
    public static func cgColor(_ color: NSColor, for appearance: NSAppearance) -> CGColor {
        var value = color.cgColor
        appearance.performAsCurrentDrawingAppearance { value = color.usingColorSpace(.sRGB)?.cgColor ?? color.cgColor }
        return value
    }

    // Surfaces
    public static let surface = color(0xFFFFFF, 0x19191B)
    public static let toolbar = color(0xF6F6F4, 0x232322)
    public static let aside = color(0xFBFBFA, 0x1F1F1E)
    public static let today = color(0xFCFCFB, 0x1B1B1D)
    public static let track = color(0xEBEBE8, 0x2C2C2A)
    public static let sunken = color(0xF1F1EE, 0x272725)
    public static let hover = color(0xF6F6F4, 0x252524)
    public static let control = color(0xFFFFFF, 0x2A2A28)
    public static let segOn = color(0xFFFFFF, 0x3A3A38)
    public static let popBackground = color(0xFFFFFF, 0x262625)
    public static let toastBackground = color(0x18181A, 0x2E2E2C)
    public static let toastText = color(0xFFFFFF, 0xEDEDEA)
    public static let desk = color(0xE9E9E6, 0x0E0E0E)
    /// The window behind the organizer's cards (bar, gaps): a step below the cards so tasks, calendar and Claude
    /// read as separate panels.
    /// A list item drawn as its own card inside a panel (task rows).
    public static let card = color(0xF4F3F1, 0x242426)
    /// Claude's panel: a warm paper beside the white calendar, so the two cards read as different places.
    public static let assistantSurface = color(0xF8F6F1, 0x221F1C)
    public static let canvas = color(0x0E0E0F, 0x0E0E0F)
    // Lines
    public static let line = color(0xE6E6E2, 0x333331)
    public static let lineStrong = color(0xDADAD6, 0x3D3D3A)
    public static let hair = color(0xEFEFEC, 0x2A2A28)
    public static let grid = color(0xF1F1EE, 0x29292C)
    public static let windowBorder = color(0xDADAD6, 0x3A3A38)
    // Text
    public static let text = color(0x18181A, 0xEDEDEA)
    public static let text2 = color(0x62625E, 0xA3A39E)
    public static let text3 = color(0x3D3D3A, 0xCFCFCB)
    public static let muted = color(0x8C8C88, 0x7A7A75)
    public static let primary = color(0x18181A, 0xEDEDEA)
    public static let onPrimary = color(0xFFFFFF, 0x18181A)
    // Meaning
    public static let accent = color(0x2F4FD8, 0x8EA2FF)
    public static let activeBackground = color(0xEEF2FF, 0x1F2645)
    public static let deep = color(0x6F86E3, 0x7F95F0)
    public static let deepFill = color(0xE3E9FF, 0x25305C)
    public static let shallow = color(0xAD8638, 0xC9A35A)
    public static let shallowFill = color(0xFCEBCF, 0x3D3020)
    public static let routineFill = color(0xEDEDEA, 0x2E2E2C)
    public static let event = color(0x8C8C88, 0x74746F)
    public static let now = color(0xE5484D, 0xFF6369)
    public static let warnBackground = color(0xFFF6E6, 0x2E2618)
    public static let warnLine = color(0xF4E1BF, 0x594524)
    public static let warnText = color(0x9A5F0E, 0xE5AC62)
    public static let ok = color(0x2E9E6B, 0x3DBE84)
    public static let claude = color(0xD97757, 0xD97757)
    public static let error = color(0xA8231A, 0xFF6369)
    /// Highlighted menu row.
    public static let menuHighlight = color(0x2F4FD8, 0x3D5AE0)
    // Translucent
    public static let scrim = color(0x18181A, 0x000000, alpha: 0.22, darkAlpha: 0.45)
    public static let phoneStripe = color(0x6B6B67, 0xC8C8C3, alpha: 0.28, darkAlpha: 0.20)
    public static let scrollThumb = color(0x000000, 0xFFFFFF, alpha: 0.22, darkAlpha: 0.26)
    public static let logoRing = color(0x000000, 0xFFFFFF, alpha: 0, darkAlpha: 0.16)
    /// Shadow colour of popovers (pop-shadow: rgba(0,0,0,.14) light, .55 dark) and their 1 px ring.
    public static let popShadow = color(0x000000, 0x000000, alpha: 0.14, darkAlpha: 0.55)
    public static let popRing = color(0x000000, 0xFFFFFF, alpha: 0.06, darkAlpha: 0.08)
    /// The 1 px edge of an organizer card over the canvas.
    public static let cardRing = color(0x000000, 0xFFFFFF, alpha: 0, darkAlpha: 0.12)

    /// The 11 Google Calendar event colours (same in both themes; in dark they are only borders and dots).
    public static let googleColors: [(id: String, name: String, color: NSColor)] = [
        ("11", "Tomate", rgb(0xD50000)), ("4", "Flamenco", rgb(0xE67C73)), ("6", "Mandarina", rgb(0xF4511E)),
        ("5", "Plátano", rgb(0xF6BF26)), ("2", "Salvia", rgb(0x33B679)), ("10", "Albahaca", rgb(0x0B8043)),
        ("7", "Pavo real", rgb(0x039BE5)), ("9", "Arándano", rgb(0x3F51B5)), ("1", "Lavanda", rgb(0x7986CB)),
        ("3", "Uva", rgb(0x8E24AA)), ("8", "Grafito", rgb(0x616161)),
    ]
    public static func googleColor(_ id: String?) -> NSColor? { googleColors.first { $0.id == id }?.color }
    /// Google Meet's green (the video icon).
    public static let meet = rgb(0x1E8E3E)
    /// Violet of the lucide project icons (Personal, Organizador, Servidor HP).
    public static let projectViolet = rgb(0x8B5CF6)
    public static let white = rgb(0xFFFFFF)
    public static let black = rgb(0x000000)

    /// Draws the 1 px pop ring and the soft pop shadow around a rounded box, then fills it with `fill`.
    public static func drawPopover(_ path: NSBezierPath, fill: NSColor = popBackground, blur: CGFloat = 32, offset: CGFloat = 12) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = popShadow
        shadow.shadowOffset = NSSize(width: 0, height: -offset); shadow.shadowBlurRadius = blur; shadow.set()
        fill.setFill(); path.fill()
        NSGraphicsContext.restoreGraphicsState()
        popRing.setStroke(); path.lineWidth = 1; path.stroke()
    }
}

/// Lucide icons (ISC licence) the mockups use, drawn as template images tinted at draw time, so they follow the
/// theme. Shapes are the original 24 × 24 SVG with `stroke-width` 2 unless given.
public enum ThemeIcon: String, CaseIterable {
    case sun, moon, layers, history, squarePen, search, chevronDown, x, pencil, copy, trash, video, users, alignLeft
    case link, calendar, fingerprint, calendarDays, server, check

    var body: String {
        switch self {
        case .sun: #"<circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/>"#
        case .moon: #"<path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/>"#
        case .layers: #"<path d="m12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83Z"/><path d="m22 17.65-9.17 4.16a2 2 0 0 1-1.66 0L2 17.65"/><path d="m22 12.65-9.17 4.16a2 2 0 0 1-1.66 0L2 12.65"/>"#
        case .history: #"<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/>"#
        case .squarePen: #"<path d="M12 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/><path d="M18.375 2.625a1 1 0 0 1 3 3l-9.013 9.014a2 2 0 0 1-.853.505l-2.873.84a.5.5 0 0 1-.62-.62l.84-2.873a2 2 0 0 1 .506-.852z"/>"#
        case .search: #"<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>"#
        case .chevronDown: #"<path d="m6 9 6 6 6-6"/>"#
        case .x: #"<path d="M18 6 6 18"/><path d="m6 6 12 12"/>"#
        case .pencil: #"<path d="M21.17 6.81a1 1 0 0 0-3.99-3.99L3.84 16.17a2 2 0 0 0-.5.83l-1.32 4.35a.5.5 0 0 0 .62.62l4.35-1.32a2 2 0 0 0 .83-.5z"/>"#
        case .copy: #"<rect width="14" height="14" x="8" y="8" rx="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/>"#
        case .trash: #"<path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/>"#
        case .video: #"<path d="m16 13 5.22 3.48a.5.5 0 0 0 .78-.42V7.87a.5.5 0 0 0-.76-.42L16 10.5"/><rect x="2" y="6" width="14" height="12" rx="2"/>"#
        case .users: #"<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>"#
        case .alignLeft: #"<path d="M3 6h18"/><path d="M3 12h18"/><path d="M3 18h12"/>"#
        case .link: #"<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>"#
        case .calendar: #"<rect width="18" height="18" x="3" y="4" rx="2"/><path d="M16 2v4"/><path d="M8 2v4"/><path d="M3 10h18"/>"#
        case .fingerprint: #"<path d="M12 10a2 2 0 0 0-2 2c0 1.02-.1 2.51-.26 4"/><path d="M14 13.12c0 2.38 0 6.38-1 8.88"/><path d="M17.29 21.02c.12-.6.43-2.3.5-3.02"/><path d="M2 12a10 10 0 0 1 18-6"/><path d="M2 16h.01"/><path d="M21.8 16c.2-2 .131-5.354 0-6"/><path d="M5 19.5C5.5 18 6 15 6 12a6 6 0 0 1 .34-2"/><path d="M8.65 22c.21-.66.45-1.32.57-2"/><path d="M9 6.8a6 6 0 0 1 9 5.2v2"/>"#
        case .calendarDays: #"<rect width="18" height="18" x="3" y="4" rx="2"/><path d="M8 2v4"/><path d="M16 2v4"/><path d="M3 10h18"/><path d="M8 14h.01"/><path d="M12 14h.01"/><path d="M16 14h.01"/><path d="M8 18h.01"/><path d="M12 18h.01"/><path d="M16 18h.01"/>"#
        case .server: #"<rect width="20" height="8" x="2" y="2" rx="2" ry="2"/><rect width="20" height="8" x="2" y="14" rx="2" ry="2"/><line x1="6" x2="6.01" y1="6" y2="6"/><line x1="6" x2="6.01" y1="18" y2="18"/>"#
        case .check: #"<path d="M20 6 9 17l-5-5"/>"#
        }
    }

    private static var cache: [String: NSImage] = [:]
    /// The black template image of the icon at `stroke` width.
    public func image(stroke: CGFloat = 2) -> NSImage {
        let key = rawValue + "@\(stroke)"
        if let image = Self.cache[key] { return image }
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width=""# + "\(stroke)" + #"" stroke-linecap="round" stroke-linejoin="round">"# + body + "</svg>"
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage(size: NSSize(width: 24, height: 24))
        image.isTemplate = true
        Self.cache[key] = image
        return image
    }
    /// Draws the icon in `rect` tinted with `color` (resolved now, so inside `draw` it follows the theme).
    public func draw(in rect: NSRect, color: NSColor, stroke: CGFloat = 2, alpha: CGFloat = 1) {
        ThemeIcon.tint(image(stroke: stroke), in: rect, color: color, alpha: alpha)
    }
    /// Draws any template image tinted with `color`.
    public static func tint(_ image: NSImage, in rect: NSRect, color: NSColor, alpha: CGFloat = 1) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setAlpha(alpha)
        context.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        color.setFill(); rect.fill(using: .sourceIn)
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

/// Claude's spark (12 strokes of #D97757, the mockups' `logos/claude.svg`), drawn as paths so it can turn.
public enum ClaudeSpark {
    static let rays: [(x: CGFloat, y: CGFloat, width: CGFloat)] = [
        (12, 2.6, 2.3), (16.6, 3.9, 2.1), (20.6, 6.9, 2.3), (21.2, 11.4, 2), (19.8, 16.8, 2.3), (16.1, 20.4, 2.1),
        (11.4, 21.4, 2.3), (6.9, 19.7, 2), (3.2, 16.2, 2.3), (2.6, 11.2, 2.1), (4.4, 5.9, 2.3), (8.3, 3.6, 2),
    ]
    /// Draws the spark in `rect` (a flipped or unflipped square), turned by `angle` radians.
    public static func draw(in rect: NSRect, angle: CGFloat = 0, alpha: CGFloat = 1, flipped: Bool = true) {
        let scale = rect.width / 24
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: rect.midX, yBy: rect.midY)
        transform.rotate(byRadians: flipped ? angle : -angle)
        transform.scaleX(by: scale, yBy: flipped ? scale : -scale)
        transform.translateX(by: -12, yBy: -12)
        transform.concat()
        Theme.claude.withAlphaComponent(alpha).setStroke()
        for ray in rays {
            let path = NSBezierPath(); path.lineCapStyle = .round; path.lineWidth = ray.width
            path.move(to: NSPoint(x: 12, y: 12)); path.line(to: NSPoint(x: ray.x, y: ray.y)); path.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
