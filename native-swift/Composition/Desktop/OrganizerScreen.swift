import AppKit
import TasksUI
import PlannerUI
import MotionSystem

/// Colours of the organizer's own chrome (the 52 px bar and the sync detail): the theme tokens of the canvas-v2
/// mockups (TopBar, EstadosV2), light and dark. The column, planner and Claude panel draw themselves.
enum OrganizerStyle {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(hex, alpha) }
    static let bar = Theme.toolbar
    static let line = Theme.line
    static let ink = Theme.text
    static let muted = Theme.text2
    static let white = Theme.surface
    static let control = Theme.control
    static let segments = Theme.track
    static let separator = Theme.grid
    static let panel = Theme.aside
    /// Sync dots: al día, sin guardar, sin conexión / sin conectar, error.
    static let ok = Theme.ok
    static let pending = Theme.warnText
    static let off = Theme.muted
    static let error = Theme.error
    static let pendingText = Theme.warnText
    /// Window buttons, drawn only by offscreen renders (the real window draws its own).
    static let windowButtons = [rgb(0xFF5F57), rgb(0xFEBC2E), rgb(0x28C840)]

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }
    /// CSS «normal» line height of a font: ascender − descender + leading.
    static func lineHeight(_ font: NSFont) -> CGFloat { font.ascender - font.descender + font.leading }
    static func width(_ text: String, _ font: NSFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
    /// Draws one line of text centred vertically in `rect` the way CSS centres a line box.
    static func draw(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, x: CGFloat? = nil) {
        let line = lineHeight(font)
        let top = rect.minY + (rect.height - line) / 2
        (text as NSString).draw(at: NSPoint(x: x ?? rect.minX, y: top + font.leading / 2), withAttributes: [.font: font, .foregroundColor: color])
    }
    /// box-shadow 0 1px 2px rgba(0,0,0,.08) under `path`, filled with `fill` (offscreen renders skip layer shadows).
    static func softShadow(_ path: NSBezierPath, fill: NSColor, alpha: CGFloat = 0.08, y: CGFloat = 1, blur: CGFloat = 2) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = Theme.black.withAlphaComponent(alpha)
        shadow.shadowOffset = NSSize(width: 0, height: -y); shadow.shadowBlurRadius = blur; shadow.set()
        fill.setFill(); path.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// One control of the organizer bar. The visible box follows the mockup's padding; the hit area is at least 28 px.
final class OrganizerButton: NSControl {
    /// A 32 px pill, like the bar's round controls («Ir a hoy»).
    var pill = false { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    enum Kind: Equatable {
        /// «Ir a hoy»: control fill, 1 px line, radius 7, 12 px semibold.
        case bordered
        /// ‹ and ›: no box, 13 px text-2.
        case arrow
        /// One option of «Día · 3 días · Semana».
        case segment
        /// The bar's notice pill («Reconectar Google», «Notion: 1 error · Ver»); `quiet` for «Abriendo Google…».
        case notice
        /// The 28 × 28 light/dark button (sun or moon).
        case theme
        /// The gear that opens Ajustes, round like the theme button.
        case settings
        /// The spark and «Claude» (or «Pensando…»).
        case claude
        /// `dw-btn-primary` («Reconectar»): primary fill, 12 px semibold, 6 × 12 padding, no border.
        case primary
        /// `dw-btn` («Ahora no»): control fill, 1 px line, 12 px regular.
        case plain
    }
    var title: String { didSet { if title != oldValue { setAccessibilityLabel(spoken ?? title); invalidateIntrinsicContentSize(); needsDisplay = true } } }
    var kind: Kind { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// The selected segment; the open Claude panel.
    var selected = false { didSet { setAccessibilityValue(selected ? "seleccionado" : nil); needsDisplay = true } }
    /// «Abriendo Google…»: the waiting pill (control fill, muted dot, text-2).
    var quiet = false { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// A proposal waits in the Claude panel: an 8 px claude dot on the corner.
    var badge = false { didSet { needsDisplay = true } }
    /// The spark's turn while Claude works (radians); nil at rest.
    var spin: CGFloat? { didSet { needsDisplay = true } }
    /// The theme icon: 0 sun (light), 1 moon (dark); the transition draws the values in between.
    var morph: CGFloat = 0 { didSet { needsDisplay = true } }
    /// The theme button's press scale (.92 → 1).
    var scale: CGFloat = 1 { didSet { needsDisplay = true } }
    var spoken: String? { didSet { setAccessibilityLabel(spoken ?? title) } }
    var handler: () -> Void
    /// Right click (the theme button's «Seguir al sistema · Claro · Oscuro»).
    var contextMenu: (() -> NSMenu)?
    private(set) var pressed = false
    /// Hover and press, as every control of the app answers them (the theme button keeps its own press scale).
    private(set) var feedback: ControlFeedback!

    init(_ title: String, kind: Kind, handler: @escaping () -> Void = {}) {
        self.title = title; self.kind = kind; self.handler = handler
        super.init(frame: .zero)
        feedback = ControlFeedback(self, scales: kind != .theme)
        setAccessibilityElement(true); setAccessibilityRole(kind == .segment ? .radioButton : .button); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var titleFont: NSFont {
        switch kind {
        case .bordered, .claude, .primary: OrganizerStyle.font(12, .semibold)
        case .plain: OrganizerStyle.font(12)
        case .arrow: OrganizerStyle.font(13)
        case .segment: OrganizerStyle.font(12, selected ? .semibold : .regular)
        case .notice: OrganizerStyle.font(12, quiet ? .regular : .semibold)
        case .theme, .settings: OrganizerStyle.font(12)
        }
    }
    /// Horizontal and vertical padding plus the border, as in the mockup.
    private var padding: (x: CGFloat, y: CGFloat, border: CGFloat) {
        switch kind {
        case .bordered, .plain: (pill ? 12 : 10, 5, 1)
        case .primary: (12, 6, 0)
        case .arrow: (6, 4, 0)
        case .segment: (10, 4, 0)
        case .notice, .theme, .settings, .claude: (0, 0, 1)
        }
    }
    /// The box the mockup draws.
    var visualSize: NSSize {
        let font = titleFont, text = ceil(OrganizerStyle.width(title, font))
        switch kind {
        case .notice: return NSSize(width: 10 + 7 + 7 + text + 11 + 2, height: 28)
        // The bar's round controls (Woday's chrome): 32 px circles and a 32 px pill.
        case .theme, .settings, .arrow: return NSSize(width: 32, height: 32)
        case .claude: return NSSize(width: 10 + 16 + 6 + text + 13 + 2, height: 32)
        default:
            let p = padding
            if pill { return NSSize(width: ceil(text + 2 * (p.x + p.border)), height: 32) }
            return NSSize(width: ceil(text + 2 * (p.x + p.border)), height: OrganizerStyle.lineHeight(font) + 2 * (p.y + p.border))
        }
    }
    /// Where the box sits inside the (possibly larger) hit frame.
    var visualRect: NSRect {
        let size = visualSize
        return NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }
    override var intrinsicContentSize: NSSize {
        let size = visualSize
        return NSSize(width: size.width, height: max(28, size.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        var box = visualRect
        if kind == .theme, scale != 1 {
            box = NSRect(x: box.midX - box.width * scale / 2, y: box.midY - box.height * scale / 2, width: box.width * scale, height: box.height * scale)
        }
        let p = padding, font = titleFont
        let radius: CGFloat = kind == .segment ? 6 : kind == .notice ? 14 : pill || [.arrow, .theme, .settings, .claude].contains(kind) ? box.height / 2 : 7
        let inner = box.insetBy(dx: p.border / 2, dy: p.border / 2)
        let shape = NSBezierPath(continuousRect: inner, radius: radius - p.border / 2)
        shape.lineWidth = 1
        var text = Theme.text
        switch kind {
        case .bordered, .plain:
            Theme.control.setFill(); shape.fill(); Theme.line.setStroke(); shape.stroke()
        case .primary:
            Theme.primary.setFill(); shape.fill(); text = Theme.onPrimary
        case .arrow:
            Theme.control.setFill(); shape.fill()
            text = feedback.blend(Theme.text2, Theme.text)
        case .segment:
            if selected { OrganizerStyle.softShadow(NSBezierPath(continuousRect: box, radius: radius), fill: Theme.segOn) }
            else { text = feedback.blend(Theme.text2, Theme.text) }
        case .notice:
            (quiet ? Theme.control : Theme.warnBackground).setFill(); shape.fill()
            (quiet ? Theme.line : Theme.warnLine).setStroke(); shape.stroke()
            if quiet { text = Theme.text2 }
            let dot = NSRect(x: box.minX + 1 + 10, y: (box.midY - 3.5).rounded(), width: 7, height: 7)
            (quiet ? Theme.muted : Theme.warnText).setFill(); NSBezierPath(ovalIn: dot).fill()
            OrganizerStyle.draw(title, in: box, font: font, color: text, x: dot.maxX + 7)
        case .theme:
            (pressed || scale < 1 ? Theme.track : Theme.control).setFill(); shape.fill(); Theme.line.setStroke(); shape.stroke()
            ThemeGlyph.draw(in: NSRect(x: box.midX - 8, y: box.midY - 8, width: 16, height: 16), morph: morph, color: Theme.text2)
        case .settings:
            (selected ? Theme.track : Theme.control).setFill(); shape.fill(); Theme.line.setStroke(); shape.stroke()
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: [feedback.blend(Theme.text2, Theme.text)]))
            if let gear = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                gear.draw(in: NSRect(x: box.midX - gear.size.width / 2, y: box.midY - gear.size.height / 2, width: gear.size.width, height: gear.size.height),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        case .claude:
            if selected {
                Theme.track.setFill(); shape.fill()
                // inset 0 1px 2px rgba(0,0,0,.08)
                NSGraphicsContext.saveGraphicsState(); shape.addClip()
                let inset = NSBezierPath(rect: inner.insetBy(dx: -6, dy: -6)); inset.append(NSBezierPath(continuousRect: inner.offsetBy(dx: 0, dy: 1), radius: radius))
                inset.windingRule = .evenOdd
                let shadow = NSShadow(); shadow.shadowColor = Theme.black.withAlphaComponent(0.08); shadow.shadowOffset = NSSize(width: 0, height: -1); shadow.shadowBlurRadius = 2; shadow.set()
                Theme.black.setFill(); inset.fill()
                NSGraphicsContext.restoreGraphicsState()
                Theme.lineStrong.setStroke(); shape.stroke()
            } else { Theme.control.setFill(); shape.fill(); Theme.line.setStroke(); shape.stroke() }
            let spark = NSRect(x: box.minX + 1 + 10, y: box.midY - 8, width: 16, height: 16)
            ClaudeSpark.draw(in: spark, angle: spin ?? 0, alpha: spin == nil ? 1 : 0.75)
            OrganizerStyle.draw(title, in: box, font: font, color: Theme.text, x: spark.maxX + 6)
            if badge {
                let dot = NSRect(x: box.maxX - 5, y: box.minY - 3, width: 8, height: 8)
                Theme.toolbar.setFill(); NSBezierPath(ovalIn: dot.insetBy(dx: -2, dy: -2)).fill()
                Theme.claude.setFill(); NSBezierPath(ovalIn: dot).fill()
            }
        }
        if [.bordered, .plain, .primary, .arrow, .segment].contains(kind) {
            if !(kind == .segment && selected) { feedback.fill(NSBezierPath(continuousRect: box, radius: radius), kind == .primary ? .primary : .surface) }
            let content = NSRect(x: box.minX + p.x + p.border, y: box.minY + p.border, width: box.width - 2 * (p.x + p.border), height: box.height - 2 * p.border)
            let x = kind == .arrow ? box.midX - ceil(OrganizerStyle.width(title, font)) / 2 : content.minX
            OrganizerStyle.draw(title, in: content, font: font, color: text, x: x)
        } else if !quiet {
            feedback.fill(NSBezierPath(continuousRect: box, radius: radius))
        }
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let ring = NSBezierPath(continuousRect: box.insetBy(dx: -2, dy: -2), radius: radius + 2)
            ring.lineWidth = 2; ring.stroke()
        }
    }
    override func mouseDown(with event: NSEvent) { pressed = true; feedback.press(true); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        pressed = false; feedback.press(false); needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) { handler() }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let contextMenu else { return super.rightMouseDown(with: event) }
        contextMenu().popUp(positioning: nil, at: NSPoint(x: visualRect.minX, y: visualRect.maxY + 4), in: self)
    }
    override func menu(for event: NSEvent) -> NSMenu? { contextMenu?() }
    override func keyDown(with event: NSEvent) {
        if [" ", "\r"].contains(event.charactersIgnoringModifiers ?? "") { handler() } else { super.keyDown(with: event) }
    }
    override func accessibilityPerformPress() -> Bool { handler(); return true }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let contextMenu else { return false }
        contextMenu().popUp(positioning: nil, at: NSPoint(x: visualRect.minX, y: visualRect.maxY + 4), in: self); return true
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
}

/// The sun ↔ moon icon of the theme button (TemaTransicion): at 0 the lucide sun (core r 4 and eight rays); towards 1
/// the rays shrink and turn 90° while the core grows to r 9, then the moon's cut-out enters from the top right.
enum ThemeGlyph {
    /// The icon at `morph` (0…1 over the 0–380 ms of the storyboard, linear in time).
    static func draw(in rect: NSRect, morph: CGFloat, color: NSColor) {
        let t = max(0, min(1, morph)) * 380
        let rays = easeIn(min(1, t / 180)), cut = easeOut(max(0, min(1, (t - 200) / 180)))
        let scale = rect.width / 24
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY); transform.scale(by: scale); transform.concat()
        color.setStroke()
        if rays < 1 {
            NSGraphicsContext.saveGraphicsState()
            let turn = NSAffineTransform()
            turn.translateX(by: 12, yBy: 12); turn.rotate(byDegrees: 90 * rays); turn.scale(by: 1 - rays); turn.translateX(by: -12, yBy: -12)
            turn.concat()
            for (a, b) in [((12, 2), (12, 4)), ((12, 20), (12, 22)), ((4.93, 4.93), (6.34, 6.34)), ((17.66, 17.66), (19.07, 19.07)),
                           ((2, 12), (4, 12)), ((20, 12), (22, 12)), ((6.34, 17.66), (4.93, 19.07)), ((19.07, 4.93), (17.66, 6.34))] as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
                let ray = NSBezierPath(); ray.lineWidth = 2; ray.lineCapStyle = .round
                ray.move(to: NSPoint(x: a.0, y: a.1)); ray.line(to: NSPoint(x: b.0, y: b.1)); ray.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let radius = 4 + 5 * rays
        let core = NSBezierPath(ovalIn: NSRect(x: 12 - radius, y: 12 - radius, width: 2 * radius, height: 2 * radius)); core.lineWidth = 2
        if cut > 0 {
            let center = NSPoint(x: 24.5 - 6 * cut, y: -0.5 + 6 * cut), r: CGFloat = 6.6
            let hole = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)); hole.lineWidth = 2
            // The core without the cut-out, then the cut-out's edge inside the core.
            NSGraphicsContext.saveGraphicsState()
            let outside = NSBezierPath(rect: NSRect(x: -4, y: -4, width: 32, height: 32)); outside.append(hole.copy() as! NSBezierPath)
            outside.windingRule = .evenOdd; outside.addClip(); core.stroke()
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(ovalIn: NSRect(x: 3, y: 3, width: 18, height: 18)).addClip(); hole.stroke()
            NSGraphicsContext.restoreGraphicsState()
        } else { core.stroke() }
        NSGraphicsContext.restoreGraphicsState()
    }
    static func easeIn(_ x: CGFloat) -> CGFloat { x * x * x }
    static func easeOut(_ x: CGFloat) -> CGFloat { 1 - pow(1 - x, 3) }
}

/// «Día · 3 días · Semana»: track tray, radius 8, padding 2; the selected option is seg-on with a soft shadow.
final class OrganizerSegments: NSView {
    let buttons: [PlannerMode: OrganizerButton]
    var onSelect: (PlannerMode) -> Void = { _ in }
    var mode: PlannerMode = .threeDays {
        didSet { for (key, button) in buttons { button.selected = key == mode }; invalidateIntrinsicContentSize(); needsLayout = true; needsDisplay = true }
    }
    override init(frame: NSRect) {
        var made: [PlannerMode: OrganizerButton] = [:]
        for mode in PlannerMode.allCases { made[mode] = OrganizerButton(mode.title, kind: .segment) }
        buttons = made
        super.init(frame: frame)
        for mode in PlannerMode.allCases {
            let button = made[mode]!
            button.handler = { [weak self] in self?.mode = mode; self?.onSelect(mode) }
            addSubview(button)
        }
        self.mode = .threeDays
        setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel("Vista")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    private var widths: [CGFloat] { PlannerMode.allCases.map { buttons[$0]!.visualSize.width } }
    var visualSize: NSSize {
        NSSize(width: widths.reduce(0, +) + 4, height: (buttons[.day]?.visualSize.height ?? 22) + 4)
    }
    override var intrinsicContentSize: NSSize { NSSize(width: visualSize.width, height: max(28, visualSize.height)) }
    var trayRect: NSRect {
        let size = visualSize
        return NSRect(x: 0, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }
    override func layout() {
        super.layout()
        var x = trayRect.minX + 2
        for (mode, width) in zip(PlannerMode.allCases, widths) {
            buttons[mode]!.frame = NSRect(x: x, y: trayRect.minY + 2, width: width, height: trayRect.height - 4); x += width
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.track.setFill(); NSBezierPath(continuousRect: trayRect, radius: 8).fill()
    }
    override func accessibilityChildren() -> [Any]? { PlannerMode.allCases.map { buttons[$0]! } }
}

/// The calendar card's title (24 px semibold), read by VoiceOver as a heading.
final class OrganizerTitle: NSView {
    static let font = OrganizerStyle.font(26, .bold)
    var text = "" { didSet { setAccessibilityLabel(text); needsDisplay = true } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    var textWidth: CGFloat { ceil(OrganizerStyle.width(text, Self.font)) }
    override func draw(_ dirtyRect: NSRect) {
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let line = OrganizerStyle.lineHeight(Self.font)
        (text as NSString).draw(with: NSRect(x: 0, y: (bounds.height - line) / 2 + Self.font.leading / 2 + Self.font.ascender, width: bounds.width, height: line),
                                options: [.truncatesLastVisibleLine],
                                attributes: [.font: Self.font, .foregroundColor: OrganizerStyle.ink, .paragraphStyle: style])
    }
}

/// One origin in the sync detail: dot, name and how it is.
struct OrganizerStatusLine: Equatable {
    enum Tone: Equatable { case ok, syncing, pending, off, error }
    var name: String, note: String, tone: Tone
    var text: String { name.isEmpty ? note : name + ": " + note }
}

/// The sync detail under the bar's error notice («Notion: 1 error · Ver»): pop background, radius 12, pop shadow;
/// one 36 px row per origin and «Reintentar».
final class OrganizerStatusDetail: NSView {
    static let shadow: CGFloat = 24
    var lines: [OrganizerStatusLine] = [] { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    var box: NSRect { bounds.insetBy(dx: Self.shadow, dy: Self.shadow) }
    func height(width: CGFloat) -> CGFloat { 6 + CGFloat(lines.count) * 36 + 44 + 2 * Self.shadow }
    let retry = OrganizerButton("Reintentar", kind: .bordered)
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Detalle por origen")
        addSubview(retry)
    }
    override func layout() {
        super.layout()
        let size = retry.intrinsicContentSize
        retry.frame = NSRect(x: box.maxX - 14 - size.width, y: box.maxY - 8 - size.height, width: size.width, height: size.height)
    }
    override func accessibilityChildren() -> [Any]? { [retry] }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { lines.map(\.text).joined(separator: ". ") }
    override func hitTest(_ point: NSPoint) -> NSView? {
        box.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
    }
    override func draw(_ dirtyRect: NSRect) {
        let box = self.box, shape = NSBezierPath(continuousRect: box.insetBy(dx: 0.5, dy: 0.5), radius: 11.5)
        Theme.drawPopover(shape)
        let font = OrganizerStyle.font(12)
        for (index, line) in lines.enumerated() {
            let row = NSRect(x: box.minX + 14, y: box.minY + 6 + CGFloat(index) * 36, width: box.width - 28, height: 36)
            if index < lines.count - 1 { OrganizerStyle.separator.setFill(); NSRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1).fill() }
            let dot = NSRect(x: row.minX, y: (row.midY - 4).rounded(), width: 8, height: 8)
            switch line.tone {
            case .syncing:
                OrganizerStyle.muted.setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.5; ring.stroke()
            default:
                OrganizerStatusDetail.color(line.tone).setFill(); NSBezierPath(ovalIn: dot).fill()
            }
            let noteFont = line.tone == .pending || line.tone == .error ? OrganizerStyle.font(12, .semibold) : font
            let noteColor = line.tone == .error ? OrganizerStyle.error : line.tone == .pending ? OrganizerStyle.pendingText : OrganizerStyle.muted
            let noteWidth = min(ceil(OrganizerStyle.width(line.note, noteFont)), row.width * 0.55)
            let nameRect = NSRect(x: dot.maxX + 10, y: row.minY, width: row.width - 18 - noteWidth - 10, height: row.height)
            OrganizerStyle.draw(line.name.isEmpty ? line.note : line.name, in: nameRect, font: font, color: OrganizerStyle.ink, x: nameRect.minX)
            if !line.name.isEmpty {
                OrganizerStyle.draw(line.note, in: NSRect(x: row.maxX - noteWidth, y: row.minY, width: noteWidth, height: row.height),
                                    font: noteFont, color: noteColor)
            }
        }
    }
    static func color(_ tone: OrganizerStatusLine.Tone) -> NSColor {
        switch tone {
        case .ok: OrganizerStyle.ok
        case .syncing, .off: OrganizerStyle.off
        case .pending: OrganizerStyle.pending
        case .error: OrganizerStyle.error
        }
    }
}

/// The bar's notice slot (EstadosV2): one pill at a time, only when something needs an action.
enum OrganizerNotice: Equatable {
    /// The Google token expired or was revoked: «Reconectar Google».
    case reconnect
    /// The browser is open for the OAuth flow: «Abriendo Google…».
    case opening
    /// A sync error: «Notion: 1 error · Ver» opens the detail with «Reintentar».
    case error(String)
    /// Google Calendar is being read (launch): «Sincronizando calendario…», quiet and not clickable.
    case syncing
    /// The day drifted from its plan (a late block, a session running long, a meeting on a block): «Vas 45 min tarde
    /// · Reajustar» opens «Planificar mi día» with the rest of today already moved.
    case drift(String)
    var title: String {
        switch self {
        case .reconnect: "Reconectar Google"
        case .opening: "Abriendo Google…"
        case .syncing: "Sincronizando calendario…"
        case let .error(text): text + " · Ver"
        case let .drift(text): text + " · Reajustar"
        }
    }
}

/// The Claude panel's container: aside background, 420 px, a card like the column and the planner.
final class OrganizerAside: NSView {
    override var isFlipped: Bool { true }
    // A flat colour is the layer's own: no bitmap the size of the panel is kept for it.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.cgColor(Theme.aside, for: effectiveAppearance) }
    override func draw(_ dirtyRect: NSRect) { Theme.aside.setFill(); bounds.fill() }
}

/// The organizer window content: one 52 px bar, the tasks column (320 px), the planner as protagonist and Claude in
/// the same window — a 420 px aside opened by the bar's Claude button or ⌘J. Pure layout; the composition sets values
/// and handles every callback.
final class OrganizerScreen: NSView {
    enum Layout: Equatable {
        /// Column and planner.
        case plain
        /// Column, planner and the 420 px Claude aside.
        case aside
    }
    static let barHeight: CGFloat = 52
    static let columnWidth: CGFloat = 320
    static let asideWidth: CGFloat = 420
    /// Below this the aside replaces the planner instead of squeezing it.
    static let compactWidth: CGFloat = 1100
    /// Tasks, calendar and Claude are cards on the canvas: this gap around and between them, this corner radius.
    static let cardGap: CGFloat = 14
    static let cardRadius: CGFloat = 18
    /// The calendar card's header: its title and the view switch, above the calendar.
    static let cardHeader: CGFloat = 72

    let column: TaskColumnView
    let planner: PlannerView
    /// Container of the Claude panel (conversation + proposals); shown with `aiOpen`.
    let aiPanel = OrganizerAside()
    let today = OrganizerButton("Ir a hoy", kind: .bordered)
    let previous = OrganizerButton("‹", kind: .arrow)
    let next = OrganizerButton("›", kind: .arrow)
    let title = OrganizerTitle()
    let notice = OrganizerButton("", kind: .notice)
    let segments = OrganizerSegments()
    let theme = OrganizerButton("", kind: .theme)
    /// Ajustes (⌘,): calendars, connections, the day and projects.
    let settings = OrganizerButton("", kind: .settings)
    let claude = OrganizerButton("Claude", kind: .claude)
    let detailBox = OrganizerStatusDetail()
    /// Reconectar: the popover under «Reconectar Google» (and «Abriendo Google…», to try again).
    let reconnectBox = OrganizerReconnect()
    var reconnectOpen = false { didSet { reconnectBox.isHidden = !reconnectOpen; needsLayout = true } }
    /// The sync detail as text (VoiceOver and checks).
    var detail: String { detailBox.lines.map(\.text).joined(separator: "\n") }
    /// Calendar editing surfaces (start choice, editor) float above the organizer while they are open.
    var overlay: NSView? { didSet { oldValue?.removeFromSuperview(); if let overlay { addSubview(overlay) }; needsLayout = true } }
    var overlayVisible: () -> Bool = { false }
    /// BloqueEditor: the full block editor over the organizer, under the bar, while it is open.
    var blockEditor: PlannerBlockEditor? {
        didSet { oldValue?.removeFromSuperview(); if let blockEditor { addSubview(blockEditor, positioned: .above, relativeTo: nil) }; needsLayout = true }
    }
    /// Offscreen renders draw the window buttons the real title bar shows in this band.
    var drawsWindowButtons = false { didSet { needsDisplay = true } }

    var aiOpen = false {
        didSet { aiPanel.isHidden = !aiOpen; claude.selected = aiOpen; applyClaude(); needsLayout = true; needsDisplay = true }
    }
    var layoutKind: Layout { aiOpen ? .aside : .plain }
    var detailOpen = false {
        didSet {
            detailBox.isHidden = !detailOpen
            if detailOpen, subviews.last !== detailBox { addSubview(detailBox, positioned: .above, relativeTo: nil) }
            needsLayout = true
        }
    }
    /// «Cerrar el día» is offered (its chip in the Claude panel carries a dot).
    var closeDayOpen = false
    /// What the notice slot says; nil hides it.
    var barNotice: OrganizerNotice? { didSet { if barNotice != oldValue { applyNotice() } } }
    /// Claude is answering: the spark turns once every 2 s and the button says «Pensando…».
    var thinking = false { didSet { if thinking != oldValue { applyClaude() } } }
    /// A proposal waits for Ángel while the panel is closed.
    var proposalWaiting = false { didSet { applyClaude() } }
    /// The theme on screen (the button's icon): dark shows the moon.
    var dark = false { didSet { if dark != oldValue, !themeAnimating { theme.morph = dark ? 1 : 0 }; applyThemeLabel() } }
    var themeAnimating = false
    let themeTransition = ThemeTransition()
    private let themeClock = MotionClock()

    var onClaude: () -> Void = {}
    var onNotice: (OrganizerNotice) -> Void = { _ in }
    var onRetry: () -> Void = {}
    /// The theme button: switch to the other theme (fixes it; stops following the system).
    var onTheme: () -> Void = {}
    /// The gear: opens or closes Ajustes.
    var onSettings: () -> Void = {}
    /// Right click on the theme button: the menu «Seguir al sistema · Claro · Oscuro».
    var themeMenu: () -> NSMenu = { NSMenu() }
    private let spinClock = MotionClock()

    /// The button's change (TemaTransicion): the button presses .92 → 1 in 120 ms, the icon morphs (rays 0–180 ms,
    /// moon 200–380 ms; backwards towards light) and the window crossfades to the new theme as macOS does: a
    /// Core Animation fade the render server draws, with no copy of the window on the CPU. `change` switches the
    /// app's appearance; pressing again during the change starts the new fade from what is drawn.
    func switchTheme(toDark target: Bool, change: () -> Void) {
        themeClock.finish()
        let start = theme.morph, goal: CGFloat = target ? 1 : 0
        themeAnimating = true
        themeTransition.crossfade(self)
        change()
        guard Motion.canAnimate(theme) else { themeAnimating = false; theme.scale = 1; theme.morph = goal; return }
        theme.scale = 0.92
        themeClock.start(for: theme, frame: { [weak self] time in
            guard let self else { return false }
            theme.scale = time < 0.12 ? 0.92 + 0.08 * CGFloat(time / 0.12) : 1
            theme.morph = start + (goal - start) * CGFloat(min(1, time / 0.38))
            return time < ThemeTransition.total
        }, stop: { [weak self] in
            guard let self else { return }
            themeAnimating = false; theme.scale = 1; theme.morph = dark ? 1 : 0
        })
    }
    /// The system switched theme while the app follows it: a 200 ms crossfade (150 ms under Reduce Motion).
    func followSystemTheme(dark value: Bool) {
        guard value != dark, !themeAnimating else { dark = value; return }
        themeTransition.crossfade(self)
        dark = value
    }

    /// Shows the calendar editor above everything while it is open.
    func refreshOverlay() {
        guard let overlay else { return }
        overlay.isHidden = !overlayVisible()
        if !overlay.isHidden, subviews.last !== overlay { addSubview(overlay, positioned: .above, relativeTo: nil) }
    }

    init(column: TaskColumnView, planner: PlannerView) {
        self.column = column; self.planner = planner
        super.init(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        planner.showsToolbar = false
        claude.handler = { [weak self] in self?.onClaude() }
        notice.handler = { [weak self] in
            guard let self, let barNotice, barNotice != .syncing else { return }
            switch barNotice {
            case .error: detailOpen.toggle()
            case .drift: break
            default: reconnectOpen.toggle()
            }
            onNotice(barNotice)
        }
        detailBox.retry.handler = { [weak self] in self?.detailOpen = false; self?.onRetry() }
        theme.handler = { [weak self] in self?.onTheme() }
        settings.handler = { [weak self] in self?.onSettings() }
        settings.spoken = "Ajustes"; settings.toolTip = "Ajustes (⌘,)"
        theme.contextMenu = { [weak self] in self?.themeMenu() ?? NSMenu() }
        previous.spoken = "Anterior"; next.spoken = "Siguiente"
        today.handler = { [weak planner] in planner?.goToToday() }
        previous.handler = { [weak planner] in planner?.step(-1) }
        next.handler = { [weak planner] in planner?.step(1) }
        segments.onSelect = { [weak planner] mode in planner?.select(mode) }
        today.pill = true
        // The bar sits on the dark canvas in both themes.
        for view in [today, previous, next, notice, settings, theme, claude] as [NSView] { view.appearance = NSAppearance(named: .darkAqua) }
        detailBox.isHidden = true
        reconnectBox.isHidden = true
        reconnectBox.later.handler = { [weak self] in self?.reconnectOpen = false }
        aiPanel.isHidden = true
        for view in [column, planner, aiPanel, today, previous, next, title, notice, segments, settings, theme, claude, detailBox, reconnectBox] as [NSView] {
            addSubview(view)
        }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Organizador")
        applyNotice(); applyClaude(); applyThemeLabel()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private func applyNotice() {
        notice.isHidden = barNotice == nil
        notice.title = barNotice?.title ?? ""
        notice.quiet = barNotice == .opening || barNotice == .syncing
        // Only the waiting pill is not a button: no hand, no tooltip about Google's access.
        notice.feedback.cursor = barNotice == .syncing ? nil : .pointingHand
        if case .drift = barNotice { notice.toolTip = "Propone el resto del día recolocado; no cambia nada hasta que lo aceptes" }
        else { notice.toolTip = barNotice == .syncing ? nil : "El acceso a Google caduca cada 7 días mientras la app está en modo de prueba" }
        if case .error = barNotice {} else { detailOpen = false }
        if barNotice != .reconnect && barNotice != .opening { reconnectOpen = false }
        needsLayout = true
    }

    private func applyClaude() {
        claude.title = thinking ? "Pensando…" : "Claude"
        claude.spoken = aiOpen ? "Cerrar Claude" : "Abrir Claude"
        claude.toolTip = (aiOpen ? "Cerrar Claude" : "Abrir Claude") + " (⌘J)"
        claude.badge = proposalWaiting && !aiOpen
        if thinking {
            // One turn every 2 s; with Reduce Motion the spark stays still and dimmed.
            claude.spin = .pi / 6
            if !Motion.reduced {
                spinClock.start(for: claude, frame: { [weak self] time in
                    self?.claude.spin = CGFloat(time.truncatingRemainder(dividingBy: 2) / 2) * 2 * .pi; return self?.thinking ?? false
                }, stop: {})
            }
        } else { spinClock.cancel(); claude.spin = nil }
        needsLayout = true
    }

    private func applyThemeLabel() {
        let label = dark ? "Tema oscuro · pulsa para claro" : "Tema claro · pulsa para oscuro"
        theme.spoken = label; theme.toolTip = label
    }

    func setStatus(_ lines: [OrganizerStatusLine]) {
        detailBox.lines = lines
        needsLayout = true
    }

    /// Sets the bar's title and the selected range from the planner.
    func syncBar() {
        title.text = planner.rangeTitle
        segments.mode = planner.state.mode
        needsLayout = true
    }

    override func layout() {
        super.layout()
        layoutBar()
        let gap = Self.cardGap, top = Self.barHeight, height = max(0, bounds.height - top - gap)
        column.isHidden = false
        column.drawsEdge = false; column.heading = "Tareas"
        // Woday: the task list is the sidebar, dark on the canvas in both themes; the calendar and Claude are the cards.
        column.appearance = NSAppearance(named: .darkAqua); column.surface = Theme.canvas
        column.frame = NSRect(x: gap, y: top, width: Self.columnWidth, height: height)
        let rest = column.frame.maxX + gap
        switch layoutKind {
        case .plain:
            planner.isHidden = false
            planner.frame = NSRect(x: rest, y: top, width: max(0, bounds.width - gap - rest), height: height)
        case .aside:
            let aside = NSRect(x: bounds.width - gap - Self.asideWidth, y: top, width: Self.asideWidth, height: height)
            if bounds.width < Self.compactWidth {
                planner.isHidden = true
                aiPanel.frame = NSRect(x: rest, y: top, width: max(0, bounds.width - gap - rest), height: height)
            } else {
                planner.isHidden = false
                planner.frame = NSRect(x: rest, y: top, width: max(0, aside.minX - gap - rest), height: height)
                aiPanel.frame = aside
            }
        }
        styleCards()
        layoutCalendarHeader()
        aiPanel.subviews.first?.frame = aiPanel.bounds
        let width: CGFloat = 340, shadow = OrganizerStatusDetail.shadow
        let detailHeight = detailBox.height(width: width)
        detailBox.frame = NSRect(x: min(bounds.width - 16, notice.frame.maxX) - width - shadow, y: Self.barHeight + 6 - shadow,
                                 width: width + 2 * shadow, height: detailHeight)
        let pill = convert(notice.visualRect, from: notice), margin = OrganizerReconnect.shadow
        reconnectBox.frame = NSRect(x: min(bounds.width - 8 - OrganizerReconnect.width - margin, pill.midX - OrganizerReconnect.width / 2 - margin),
                                    y: pill.maxY + 10 - margin, width: OrganizerReconnect.width + 2 * shadow, height: reconnectBox.height)
        overlay?.frame = bounds
        blockEditor?.frame = NSRect(x: 0, y: top, width: bounds.width, height: bounds.height - top)
    }

    /// Flex row (TopBar) on the dark canvas, drawn in the dark appearance: padding 16, gap 10, window buttons
    /// (3 × 12 + 14), «Ir a hoy», ‹ ›, a spacer, then the notice (margin-right 4), the gear, the theme button (margin-left 4)
    /// and Claude. The title and the view switch head the calendar card instead.
    private func layoutBar() {
        let bar = Self.barHeight, gap: CGFloat = 8
        func place(_ view: NSView, x: CGFloat, visual: NSSize, hit: NSSize) -> CGFloat {
            view.frame = NSRect(x: x - (hit.width - visual.width) / 2, y: ((bar - hit.height) / 2), width: hit.width, height: hit.height)
            return x + visual.width
        }
        var x: CGFloat = 16 + 12 + gap + 12 + gap + 12 + 14 + gap
        for button in [today, previous, next] {
            x = place(button, x: x, visual: button.visualSize, hit: button.intrinsicContentSize) + gap
        }
        var right = bounds.width - 16
        for (view, before) in [(claude, 0), (theme, 4), (settings, 0)] as [(OrganizerButton, CGFloat)] {
            right -= view.visualSize.width
            _ = place(view, x: right, visual: view.visualSize, hit: view.intrinsicContentSize)
            right -= gap + before
        }
        if !notice.isHidden {
            right -= 4 + notice.visualSize.width
            _ = place(notice, x: right, visual: notice.visualSize, hit: notice.intrinsicContentSize)
            right -= gap
        }
    }

    /// The calendar card's title (left) and view switch (right), in the room the planner leaves at its top.
    private func layoutCalendarHeader() {
        planner.topInset = Self.cardHeader
        title.isHidden = planner.isHidden; segments.isHidden = planner.isHidden
        let card = planner.frame, inset: CGFloat = 24
        let visual = segments.visualSize, height = segments.intrinsicContentSize.height
        let right = card.maxX - inset - planner.topTrailing
        segments.frame = NSRect(x: right - visual.width, y: card.minY + 41 - height / 2, width: visual.width, height: height)
        let lineHeight = ceil(OrganizerStyle.lineHeight(OrganizerTitle.font))
        let left = card.minX + inset
        title.frame = NSRect(x: left, y: card.minY + 41 - lineHeight / 2, width: max(0, min(title.textWidth + 2, segments.frame.minX - 12 - left)), height: lineHeight)
    }

    /// Rounds the three panels and rings them, resolving the ring for the current theme.
    private func styleCards() {
        for card in [planner, aiPanel] as [NSView] {
            card.wantsLayer = true
            guard let layer = card.layer else { continue }
            layer.cornerRadius = Self.cardRadius; layer.cornerCurve = .continuous; layer.masksToBounds = true
            layer.borderWidth = 0.5; layer.borderColor = Theme.cgColor(Theme.cardRing, for: effectiveAppearance)
        }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); styleCards() }

    // In the window the canvas is the layer's colour (no bitmap the size of the window); offscreen renders draw.
    override var wantsUpdateLayer: Bool { !drawsWindowButtons }
    override func updateLayer() { layer?.backgroundColor = Theme.cgColor(Theme.canvas, for: effectiveAppearance) }
    override func draw(_ dirtyRect: NSRect) {
        Theme.canvas.setFill(); bounds.fill()
        if drawsWindowButtons {
            for (index, color) in OrganizerStyle.windowButtons.enumerated() {
                color.setFill(); NSBezierPath(ovalIn: NSRect(x: 16 + CGFloat(index) * 22, y: 20, width: 12, height: 12)).fill()
            }
        }
    }

    override func accessibilityChildren() -> [Any]? {
        let bar: [NSView] = [today, previous, next, title, notice, segments, settings, theme, claude].filter { !$0.isHidden }
        let body: [NSView] = [column, planner, aiPanel, detailBox].filter { !$0.isHidden }
        return bar + body
    }
}
