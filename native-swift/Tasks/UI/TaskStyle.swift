import AppKit

/// The only place with colour values in this module (tests reject literals elsewhere): the shared light/dark tokens
/// (tokens.css), resolved by the appearance each view draws in. The origin dots are the one coloured signal and always
/// sit next to the origin's name.
final class TaskStyle {
    init() {}

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(hex, alpha) }
    var foreground: NSColor { Theme.text }
    var background: NSColor { Theme.surface }
    /// Text and checks on a `foreground` fill.
    var onForeground: NSColor { Theme.onPrimary }
    /// A field or an open checkbox.
    var field: NSColor { Theme.control }
    /// The selected tab.
    var pillBackground: NSColor { Theme.segOn }
    var muted: NSColor { Theme.text2 }
    /// The column's right border.
    var line: NSColor { Theme.line }
    /// The capacity track.
    var track: NSColor { Theme.hair }
    /// The tabs' tray.
    var tray: NSColor { Theme.sunken }
    /// A hovered or selected row.
    var soft: NSColor { Theme.hover }
    /// A task row's resting card.
    var card: NSColor { Theme.card }
    /// The task being worked on now, and its «EN CURSO».
    var activeBackground: NSColor { Theme.activeBackground }
    var active: NSColor { Theme.accent }
    /// The start controls (a row's ▶, the card's «Empezar»), as the planner's: the accent ▶ on a quiet accent
    /// surface with a faint accent ring, never a white or black disc.
    var startFill: NSColor { Theme.activeBackground }
    var startGlyph: NSColor { Theme.accent }
    var startRing: NSColor { Theme.color(0x2F4FD8, 0x8EA2FF, alpha: 0.28, darkAlpha: 0.32) }
    var postponed: NSColor { Theme.warnText }
    var alertBackground: NSColor { Theme.warnBackground }
    var alertBorder: NSColor { Theme.warnLine }
    /// The checkbox's border (a native checkbox's grey).
    var control: NSColor { Theme.color(0x767676, 0x8A8A85) }
    var danger: NSColor { Theme.error }
    /// Priority 1 («Hoy · P1»): the same red as Todoist's P1.
    var urgent: NSColor { Theme.error }
    var shadow: NSColor { Theme.color(0x000000, 0x000000, alpha: 0.08, darkAlpha: 0.3) }

    func origin(_ origin: TaskOrigin) -> NSColor {
        switch origin {
        case .todoist: return Theme.color(0xDB4C3F, 0xE5675B)
        case .reminders: return Theme.color(0xC76A00, 0xFF9F0A)
        case let .notion(workspace, _):
            if TaskText.isPersonal(workspace) { return Theme.color(0x37352F, 0xCFCFCB) }
            if workspace.lowercased() == "budgy" { return Theme.ok }
            return Theme.color(0x1F77B4, 0x5AA5E0)
        }
    }

    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { NSFont.systemFont(ofSize: size, weight: weight) }
    func digits(_ size: CGFloat) -> NSFont { NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular) }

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
    /// The selected tab: `--seg-on`, radius 6, `box-shadow: 0 1px 2px rgba(0,0,0,.08)`.
    func pill(_ rect: NSRect, radius: CGFloat = 6) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowOffset = NSSize(width: 0, height: -1); shadow.shadowBlurRadius = 2; shadow.shadowColor = self.shadow; shadow.set()
        pillBackground.setFill(); NSBezierPath(continuousRect: rect, radius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()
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

/// Borderless button drawn with the column's tokens. Kinds keep the drawing in one place.
final class TaskButton: NSButton {
    /// `switchTask`: ▶'s place while a block runs, ⇄ on the soft circle, so it never reads as a second «start».
    /// `start`: the card's «Empezar» (or «Cambiar a esta tarea»), the row's ▶ widened into a pill with its word.
    enum Kind { case checkbox(done: Bool, small: Bool), play, switchTask, more, text(prominent: Bool), tab(selected: Bool), start(switching: Bool), quiet, link, icon(ThemeIcon) }
    /// The «Empezar» pill's width for `title`: glyph, gap, word and its padding.
    static func startWidth(_ title: String, style: TaskStyle) -> CGFloat { 12 + 10 + 6 + style.width(title, startFont(style)) + 12 }
    static func startFont(_ style: TaskStyle) -> NSFont { style.font(12, .semibold) }
    var kind: Kind { didSet { needsDisplay = true; syncAccessibility() } }
    var style: TaskStyle
    var handler: () -> Void
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    private(set) var feedback: ControlFeedback!

    init(_ kind: Kind, title: String = "", label: String, style: TaskStyle, action: @escaping () -> Void) {
        self.kind = kind; self.style = style; handler = action
        super.init(frame: .zero)
        feedback = ControlFeedback(self)
        self.title = title; isBordered = false; focusRingType = .none; target = self; self.action = #selector(invoke)
        setAccessibilityLabel(label); syncAccessibility()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override var title: String { didSet { needsDisplay = true } }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }

    private func syncAccessibility() {
        switch kind {
        case let .checkbox(done, _): setAccessibilityRole(.checkBox); setAccessibilityValue(done ? 1 : 0)
        case let .tab(selected): setAccessibilityRole(.radioButton); setAccessibilityValue(selected ? 1 : 0)
        default: setAccessibilityRole(.button)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let focused = window?.firstResponder === self
        switch kind {
        case let .checkbox(done, small):
            // A native checkbox with `accent-color: #18181A`: 15 px (16 for subtasks), radius 3.
            let size: CGFloat = small ? 16 : 15
            let box = NSRect(x: ((bounds.width - size) / 2).rounded(), y: ((bounds.height - size) / 2).rounded(), width: size, height: size)
            if done {
                let filled = NSBezierPath(continuousRect: box, radius: 3)
                style.foreground.setFill(); filled.fill(); feedback.fill(filled, .primary)
                let check = NSBezierPath(); check.lineWidth = 1.8; check.lineCapStyle = .round; check.lineJoinStyle = .round
                check.move(to: NSPoint(x: box.minX + size * 0.24, y: box.minY + size * 0.52))
                check.line(to: NSPoint(x: box.minX + size * 0.42, y: box.minY + size * 0.70))
                check.line(to: NSPoint(x: box.minX + size * 0.77, y: box.minY + size * 0.31))
                style.onForeground.setStroke(); check.stroke()
            } else {
                let path = NSBezierPath(continuousRect: box.insetBy(dx: 0.5, dy: 0.5), radius: 2.5)
                style.field.setFill(); path.fill(); feedback.fill(path)
                path.lineWidth = 1; feedback.blend(style.control, style.muted).setStroke(); path.stroke()
            }
        case .play:
            let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            style.startFill.setFill(); circle.fill(); feedback.fill(circle)
            circle.lineWidth = 1; style.startRing.setStroke(); circle.stroke()
            style.startGlyph.setFill(); Self.triangle(center: NSPoint(x: bounds.midX + 0.75, y: bounds.midY)).fill()
        case .switchTask:
            let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            style.soft.setFill(); circle.fill(); feedback.fill(circle)
            Self.symbol("arrow.left.arrow.right", center: NSPoint(x: bounds.midX, y: bounds.midY), color: feedback.blend(style.muted, style.foreground))
        case .more:
            // «⋯»: three dots on a soft circle that deepens on hover.
            let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
            style.soft.setFill(); circle.fill(); feedback.fill(circle)
            let color = feedback.blend(style.muted, style.foreground)
            color.setFill()
            for offset: CGFloat in [-5, 0, 5] {
                NSBezierPath(ovalIn: NSRect(x: bounds.midX + offset - 1.5, y: bounds.midY - 1.5, width: 3, height: 3)).fill()
            }
        case let .text(prominent):
            let shape = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: bounds.height / 2)
            feedback.fill(shape)
            if prominent { style.control.setStroke(); shape.lineWidth = 1; shape.stroke() }
            style.line(title, x: 6, top: 0, width: bounds.width - 12, height: bounds.height, font: style.font(11, .medium),
                       color: prominent ? style.foreground : feedback.blend(style.muted, style.foreground), alignment: .center)
        case let .tab(selected):
            // The white pill and its shadow (which overflows the button) are drawn by the tray.
            style.line(title, x: 4, top: 0, width: bounds.width - 8, height: bounds.height, font: style.font(12, selected ? .semibold : .regular),
                       color: selected ? style.foreground : feedback.blend(style.muted, style.foreground), alignment: .center)
        case let .start(switching):
            let shape = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: (bounds.height - 1) / 2)
            style.startFill.setFill(); shape.fill(); feedback.fill(shape)
            shape.lineWidth = 1; style.startRing.setStroke(); shape.stroke()
            let glyph = NSPoint(x: 12 + 5, y: bounds.midY)
            if switching { Self.symbol("arrow.left.arrow.right", center: glyph, color: style.startGlyph) }
            else { style.startGlyph.setFill(); Self.triangle(center: NSPoint(x: glyph.x + 0.75, y: glyph.y)).fill() }
            style.line(title, x: 12 + 10 + 6, top: 0, width: bounds.width - 12 - 10 - 6 - 12, height: bounds.height,
                       font: Self.startFont(style), color: style.startGlyph)
        case .link:
            // «Ver todos»: 12 px, text colour, underlined.
            let attributes: [NSAttributedString.Key: Any] = [.font: style.font(12), .foregroundColor: feedback.blend(style.foreground, style.muted),
                                                             .underlineStyle: NSUnderlineStyle.single.rawValue]
            (title as NSString).draw(at: NSPoint(x: 0, y: 0), withAttributes: attributes)
        case let .icon(icon):
            // The cards' toolbar: an 18 px lucide icon on a hover fill.
            feedback.fill(NSBezierPath(continuousRect: bounds, radius: 7))
            icon.draw(in: NSRect(x: bounds.midX - 9, y: bounds.midY - 9, width: 18, height: 18), color: feedback.blend(style.muted, style.foreground))
        case .quiet:
            feedback.fill(NSBezierPath(continuousRect: bounds, radius: 6))
            style.line(title, x: 6, top: 0, width: bounds.width - 12, height: bounds.height, font: style.font(12), color: feedback.blend(style.muted, style.foreground))
        }
        if focused {
            style.active.setStroke()
            let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: min(bounds.height / 2, 7))
            ring.lineWidth = 1.5; ring.stroke()
        }
    }

    /// The ▶ as a path (8 × 8 at scale 1), optically centred a hair right of `center`, as the planner draws it.
    static func triangle(center: NSPoint, scale k: CGFloat = 1) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: center.x - 3 * k, y: center.y - 4 * k)); path.line(to: NSPoint(x: center.x + 4 * k, y: center.y))
        path.line(to: NSPoint(x: center.x - 3 * k, y: center.y + 4 * k)); path.close()
        return path
    }
    /// An 11 pt SF Symbol tinted `color`, centred on `center`.
    static func symbol(_ name: String, center: NSPoint, color: NSColor) {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [color]))) else { return }
        let size = symbol.size
        symbol.draw(in: NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
