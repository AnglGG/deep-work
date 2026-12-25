import AppKit

/// The organizer's colour tokens («Cielo», `docs/design-research/2026-12-21-cielo`). Dynamic colours: they resolve
/// against the drawing appearance (a view's `effectiveAppearance` inside `draw`), so a view that draws with them follows
/// «Aumentar contraste» without storing it. sRGB, as the prototype. The hour's colours are `DayDomain.DayColor`.
public enum Theme {
    public static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF)/255, green: CGFloat(hex >> 8 & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
    /// One token: `light` under aqua, `dark` under darkAqua; `high`/`highDark` replace them when the Mac asks for more
    /// contrast (Accesibilidad › Pantalla › Aumentar contraste, or a high-contrast appearance).
    public static func color(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil,
                             high: UInt32? = nil, highDark: UInt32? = nil, highAlpha: CGFloat? = nil, highDarkAlpha: CGFloat? = nil) -> NSColor {
        let lightColor = rgb(light, alpha), darkColor = rgb(dark, darkAlpha ?? alpha)
        let highLight = high == nil && highAlpha == nil ? lightColor : rgb(high ?? light, highAlpha ?? alpha)
        let highDarkColor = highDark == nil && highDarkAlpha == nil ? darkColor : rgb(highDark ?? dark, highDarkAlpha ?? darkAlpha ?? alpha)
        return NSColor(name: nil) { appearance in
            let more = isHighContrast(appearance)
            return isDark(appearance) ? (more ? highDarkColor : darkColor) : (more ? highLight : lightColor)
        }
    }
    public static func isDark(_ appearance: NSAppearance) -> Bool { appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    /// More contrast: a high-contrast appearance (the system's, or one a test sets) or the Mac's «Aumentar contraste»,
    /// which a window with a fixed theme (aqua/darkAqua set by the app) would otherwise hide.
    public static func isHighContrast(_ appearance: NSAppearance) -> Bool {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
        return match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua || systemIncreasesContrast
    }
    /// The Mac's «Aumentar contraste», read once and refreshed by `refreshContrast()` (the shell calls it on
    /// `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`); harnesses set it directly.
    public static var systemIncreasesContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    public static func refreshContrast() { systemIncreasesContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    private static var contrastWatcher: NSObjectProtocol?
    /// Follows «Aumentar contraste» while the app runs: refreshes the flag and redraws every window (dynamic colours
    /// resolve again in `draw`; layer colours are re-applied by each view's `updateLayer`/`viewDidChangeEffectiveAppearance`).
    @MainActor public static func watchContrast() {
        guard contrastWatcher == nil else { return }
        contrastWatcher = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                refreshContrast()
                func redraw(_ view: NSView) { view.needsDisplay = true; view.needsLayout = true; view.subviews.forEach(redraw) }
                for window in NSApp.windows { if let content = window.contentView { redraw(content) } }
            }
        }
    }
    /// Resolves a dynamic colour for a layer or a CGColor under `appearance`.
    public static func cgColor(_ color: NSColor, for appearance: NSAppearance) -> CGColor {
        var value = color.cgColor
        appearance.performAsCurrentDrawingAppearance { value = color.usingColorSpace(.sRGB)?.cgColor ?? color.cgColor }
        return value
    }

    /// «Cielo» (Ángel, 21/12/2026): the app is always dark, so a token is the same under any appearance (a view drawn
    /// under aqua, a popover, an offscreen render); only «Aumentar contraste» changes it.
    public static func night(_ hex: UInt32, alpha: CGFloat = 1, high: UInt32? = nil, highAlpha: CGFloat? = nil) -> NSColor {
        color(hex, hex, alpha: alpha, darkAlpha: alpha, high: high, highDark: high, highAlpha: highAlpha, highDarkAlpha: highAlpha)
    }

    // Surfaces: everything sits on black; what floats (cards, menus, fields) rises in greys.
    public static let surface = night(0x000000)
    public static let toolbar = night(0x000000)
    public static let aside = night(0x1C1C1E)
    public static let today = night(0x000000)
    public static let track = night(0x2C2C2E)
    public static let sunken = night(0x1C1C1E)
    public static let hover = night(0x1C1C1E)
    public static let control = night(0x2C2C2E)
    public static let segOn = night(0x48484A)
    public static let popBackground = night(0x1F1F21)
    /// The undo notice: ink on black, as the prototype's.
    public static let toastBackground = night(0xF5F5F7)
    public static let toastText = night(0x000000)
    public static let desk = night(0x000000)
    /// A raised card (task detail, popovers' rows).
    public static let card = night(0x1F1F21)
    public static let canvas = night(0x000000)
    /// Someone else's event, a hovered row and other quiet surfaces on black.
    public static let soft = night(0x1C1C1E, high: 0x2C2C2E)
    /// The running block's ground, under its level.
    public static let running = night(0x161618)
    /// A free gap under the pointer («1 h libre»).
    public static let gap = night(0x111113, high: 0x1C1C1E)
    // Lines
    public static let line = night(0x2A2A2C, high: 0x8E8E93)
    public static let lineStrong = night(0x48484C, high: 0xAEAEB2)
    public static let hair = night(0x2A2A2C, high: 0x636366)
    public static let grid = night(0x2A2A2C, high: 0x636366)
    /// The outline of a block whose time passed with nothing measured.
    public static let unmeasured = night(0x48484C, high: 0xAEAEB2)
    /// A control's resting outline (an unchecked checkbox): ≥ 3:1 against the popover, control and surface fills
    /// (WCAG 2.1 non-text contrast); lighter still with «Aumentar contraste».
    public static let controlOutline = night(0x98989D, high: 0xC7C7CC)
    // Text
    public static let text = night(0xF5F5F7)
    /// Secondary text: ≥ 4.5:1 on black and on every raised grey.
    public static let text2 = night(0x98989D, high: 0xC7C7CC)
    public static let text3 = night(0xD1D1D6)
    public static let muted = night(0x98989D, high: 0xC7C7CC)
    public static let primary = night(0xF5F5F7)
    public static let onPrimary = night(0x000000)
    // Meaning
    /// Focus, selection and what is under way: ink, as everything that is not an hour of the day.
    public static let accent = night(0xF5F5F7)
    /// Deep and shallow stay as data; «Cielo» paints the hour, not the kind of work.
    public static let deep = night(0xF5F5F7)
    public static let shallow = night(0x98989D)
    public static let event = night(0x8E8E93, high: 0xC7C7CC)
    public static let now = night(0xF5F5F7)
    public static let warnBackground = night(0x2E2618)
    public static let warnLine = night(0x594524)
    public static let warnText = night(0xFFB154)
    public static let ok = night(0x3DBE84)
    /// Error and distraction text: ≥ 4.5:1 on black and on the raised greys.
    public static let error = night(0xFF7070)
    /// Highlighted menu row.
    public static let menuHighlight = night(0x48484A)
    // Translucent
    public static let scrim = night(0x000000, alpha: 0.55)
    public static let logoRing = night(0xFFFFFF, alpha: 0.16)
    /// Shadow colour of popovers and their 1 px ring.
    public static let popShadow = night(0x000000, alpha: 0.55)
    public static let popRing = night(0xFFFFFF, alpha: 0.08, highAlpha: 0.45)
    /// The 1 px edge of a floating card over black.
    public static let cardRing = night(0xFFFFFF, alpha: 0.12, highAlpha: 0.5)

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
    /// Violet of the lucide project icons (Personal, Organizador, Reformas).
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

/// The system's symbols the app draws itself (what a control shows, the control draws: `NSImage(systemSymbolName:)`).
public enum ThemeIcon: String {
    case layers = "square.3.layers.3d", chevronDown = "chevron.down", x = "xmark", pencil, copy = "plus.square.on.square", trash
    case video, place = "mappin.and.ellipse", users = "person.2", alignLeft = "text.alignleft", link, calendar, fingerprint = "touchid", calendarDays = "calendar.badge.clock"
    case server = "server.rack", check = "checkmark", plus = "plus", repeats = "repeat", bell = "bell"

    private struct Drawn: Hashable { var name: String, size: CGFloat, weight: CGFloat }
    /// The logos are drawn on another thread at launch while the window asks for its own icons.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var drawn: [Drawn: NSImage] = [:]
    /// The template symbol at `size` points.
    public func image(size: CGFloat = 15, weight: NSFont.Weight = .regular) -> NSImage {
        let key = Drawn(name: rawValue, size: size, weight: weight.rawValue)
        if let known = Self.lock.withLock({ Self.drawn[key] }) { return known }
        let image = NSImage(systemSymbolName: rawValue, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight)) ?? NSImage()
        image.isTemplate = true
        Self.lock.withLock { Self.drawn[key] = image }
        return image
    }
    /// Draws the symbol centred in `rect`, as tall as text of that height, tinted with `color`.
    public func draw(in rect: NSRect, color: NSColor, weight: NSFont.Weight = .regular, alpha: CGFloat = 1) {
        let image = image(size: rect.height * 0.8, weight: weight), fit = min(1, rect.width / max(1, image.size.width), rect.height / max(1, image.size.height))
        let size = NSSize(width: image.size.width * fit, height: image.size.height * fit)
        Self.tint(image, in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height), color: color, alpha: alpha)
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
