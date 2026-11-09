import AppKit
import TasksUI
import PlannerUI

/// Colours of the organizer's own chrome (the 52 px bar and the sync detail), from the approved mockups (Main,
/// Estados). The column, planner and AI panel draw themselves. The organizer is always light.
enum OrganizerStyle {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF)/255, green: CGFloat(hex >> 8 & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
    static let bar = rgb(0xF6F6F4)
    static let line = rgb(0xE6E6E2)
    static let ink = rgb(0x18181A)
    static let muted = rgb(0x62625E)
    static let white = rgb(0xFFFFFF)
    static let segments = rgb(0xEBEBE8)
    static let separator = rgb(0xF1F1EE)
    static let panel = rgb(0xFBFBFA)
    /// Sync dots (Estados): al día, sin guardar, sin conexión / sin conectar, error.
    static let ok = rgb(0x2E9E6B)
    static let pending = rgb(0xC98A1A)
    static let off = rgb(0x8C8C88)
    static let error = rgb(0xA8231A)
    static let pendingText = rgb(0x9A5F0E)
    /// The close-day dot on the ink button (the notch's close notice).
    static let closeDot = rgb(0xF4F4F2)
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
}

/// One control of the organizer bar. The visible box follows the mockup's padding; the hit area is at least 28 px.
final class OrganizerButton: NSControl {
    enum Kind: Equatable {
        /// «Ir a hoy», «Saltar hoy», «Buscar o crear ⌘K»: white, 1 px #E6E6E2, radius 7.
        case bordered
        /// «Hablar con la IA», «Cerrar el día»: ink, white semibold text.
        case primary
        /// «Ocultar IA»: white, 1 px ink border, semibold.
        case outlined
        /// ‹ and ›: no box, 13 px muted.
        case arrow
        /// «● Al día»: dot and muted 12 px text.
        case status
        /// One option of «Día · 3 días · Semana».
        case segment
    }
    var title: String { didSet { if title != oldValue { setAccessibilityLabel(spoken ?? title); invalidateIntrinsicContentSize(); needsDisplay = true } } }
    var kind: Kind { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// The dot before the title: the sync state on «Al día», the pending close on «Cerrar el día».
    var dot: NSColor? { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// The title in red: «Revisar» for a real error.
    var warning = false { didSet { needsDisplay = true } }
    /// The selected segment.
    var selected = false { didSet { setAccessibilityValue(selected ? "seleccionado" : nil); needsDisplay = true } }
    /// Trailing part in ink (the ⌘K of «Buscar o crear ⌘K»).
    var shortcut: String? { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var spoken: String? { didSet { setAccessibilityLabel(spoken ?? title) } }
    var handler: () -> Void
    private var pressed = false

    init(_ title: String, kind: Kind, handler: @escaping () -> Void = {}) {
        self.title = title; self.kind = kind; self.handler = handler
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(kind == .segment ? .radioButton : .button); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var titleFont: NSFont {
        switch kind {
        case .bordered: OrganizerStyle.font(12, title == "Ir a hoy" ? .semibold : .regular)
        case .primary, .outlined: OrganizerStyle.font(12, .semibold)
        case .arrow: OrganizerStyle.font(13)
        case .status: OrganizerStyle.font(12)
        case .segment: OrganizerStyle.font(12, selected ? .semibold : .regular)
        }
    }
    /// Horizontal and vertical padding plus the border, as in the mockup.
    private var padding: (x: CGFloat, y: CGFloat, border: CGFloat) {
        switch kind {
        case .bordered: (title == "Ir a hoy" || title.hasPrefix("Buscar") ? 10 : 12, 5, 1)
        case .primary: (12, 6, 0)
        case .outlined: (12, 5, 1)
        case .arrow: (6, 4, 0)
        case .status: (6, 5, 0)
        case .segment: (10, 4, 0)
        }
    }
    private var textWidth: CGFloat {
        let font = titleFont
        var width = OrganizerStyle.width(title, font)
        if let shortcut { width += OrganizerStyle.width(" " + shortcut, font) }
        if dot != nil { width += kind == .status ? 7 + 6 : 6 + 6 }
        return width
    }
    /// The box the mockup draws.
    var visualSize: NSSize {
        let p = padding
        return NSSize(width: ceil(textWidth + 2 * (p.x + p.border)), height: OrganizerStyle.lineHeight(titleFont) + 2 * (p.y + p.border))
    }
    /// Where the box sits inside the (possibly larger) hit frame.
    var visualRect: NSRect {
        let size = visualSize
        return NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }
    override var intrinsicContentSize: NSSize {
        let size = visualSize
        return NSSize(width: max(size.width, kind == .arrow ? 28 : size.width), height: max(28, size.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = visualRect, p = padding, font = titleFont
        let radius: CGFloat = kind == .segment ? 6 : 7
        let shape = NSBezierPath(roundedRect: box.insetBy(dx: p.border / 2, dy: p.border / 2), xRadius: radius - p.border / 2, yRadius: radius - p.border / 2)
        var text = OrganizerStyle.ink
        switch kind {
        case .bordered:
            OrganizerStyle.white.setFill(); shape.fill(); OrganizerStyle.line.setStroke(); shape.lineWidth = 1; shape.stroke()
            if title.hasPrefix("Buscar") { text = OrganizerStyle.muted }
        case .primary:
            OrganizerStyle.ink.setFill(); NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill(); text = OrganizerStyle.white
        case .outlined:
            OrganizerStyle.white.setFill(); shape.fill(); OrganizerStyle.ink.setStroke(); shape.lineWidth = 1; shape.stroke()
        case .arrow, .status:
            text = OrganizerStyle.muted
        case .segment:
            if selected {
                // box-shadow: 0 1px 2px rgba(0,0,0,.08), drawn (offscreen renders skip layer shadows).
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
                shadow.shadowOffset = NSSize(width: 0, height: -1); shadow.shadowBlurRadius = 2; shadow.set()
                OrganizerStyle.white.setFill(); NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
                NSGraphicsContext.restoreGraphicsState()
            } else { text = OrganizerStyle.muted }
        }
        if warning { text = OrganizerStyle.error }
        if pressed { NSColor.black.withAlphaComponent(0.06).setFill(); NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill() }
        let content = NSRect(x: box.minX + p.x + p.border, y: box.minY + p.border, width: box.width - 2 * (p.x + p.border), height: box.height - 2 * p.border)
        var x = content.minX
        if let dot {
            let size: CGFloat = kind == .status ? 7 : 6
            dot.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: (content.midY - size / 2).rounded(), width: size, height: size)).fill()
            x += size + 6
        }
        OrganizerStyle.draw(title, in: content, font: font, color: text, x: x)
        if let shortcut {
            let titleWidth = OrganizerStyle.width(title + " ", font)
            OrganizerStyle.draw(shortcut, in: content, font: font, color: OrganizerStyle.ink, x: x + titleWidth)
        }
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let ring = NSBezierPath(roundedRect: box.insetBy(dx: -2, dy: -2), xRadius: radius + 2, yRadius: radius + 2)
            ring.lineWidth = 2; ring.stroke()
        }
    }
    override func mouseDown(with event: NSEvent) { pressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        pressed = false; needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) { handler() }
    }
    override func keyDown(with event: NSEvent) {
        if [" ", "\r"].contains(event.charactersIgnoringModifiers ?? "") { handler() } else { super.keyDown(with: event) }
    }
    override func accessibilityPerformPress() -> Bool { handler(); return true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
}

/// «Día · 3 días · Semana»: #EBEBE8 tray, radius 8, padding 2; the selected option is white with a soft shadow.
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
        OrganizerStyle.segments.setFill(); NSBezierPath(roundedRect: trayRect, xRadius: 8, yRadius: 8).fill()
    }
    override func accessibilityChildren() -> [Any]? { PlannerMode.allCases.map { buttons[$0]! } }
}

/// The bar's title (15 px, weight 650), read by VoiceOver as a heading.
final class OrganizerTitle: NSView {
    static let font = OrganizerStyle.font(15, NSFont.Weight(0.35))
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

/// The sync detail under «Al día» (Estados): white, 1 px #E6E6E2, radius 12, shadow 0 8 24 rgba(0,0,0,.08);
/// one 36 px row per origin.
final class OrganizerStatusDetail: NSView {
    static let shadow: CGFloat = 24
    var lines: [OrganizerStatusLine] = [] { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    var box: NSRect { bounds.insetBy(dx: Self.shadow, dy: Self.shadow) }
    func height(width: CGFloat) -> CGFloat { 6 + CGFloat(lines.count) * 36 + 6 + 2 * Self.shadow }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Detalle por origen")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { lines.map(\.text).joined(separator: ". ") }
    override func hitTest(_ point: NSPoint) -> NSView? {
        box.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
    }
    override func draw(_ dirtyRect: NSRect) {
        let box = self.box, shape = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 11.5, yRadius: 11.5)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
        shadow.shadowOffset = NSSize(width: 0, height: -8); shadow.shadowBlurRadius = 24; shadow.set()
        OrganizerStyle.white.setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        OrganizerStyle.line.setStroke(); shape.lineWidth = 1; shape.stroke()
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

/// The organizer window content: one 52 px bar, the tasks column (320 px), the planner as protagonist and the AI
/// in the same window — a 420 px aside, or, for the Cierre, the planner at 380 px and a centred conversation.
/// Pure layout; the composition sets values and handles every callback.
final class OrganizerScreen: NSView {
    enum Layout: Equatable {
        /// Column and planner.
        case plain
        /// Column, planner and the 420 px AI aside (Planificar, Replanificar, Bandeja).
        case aside
        /// Planner 380 px on the left and the conversation centred (Cierre).
        case closing
    }
    static let barHeight: CGFloat = 52
    static let columnWidth: CGFloat = 320
    static let asideWidth: CGFloat = 420
    static let closingPlannerWidth: CGFloat = 380
    /// Below this the aside replaces the planner instead of squeezing it.
    static let compactWidth: CGFloat = 1100

    let column: TaskColumnView
    let planner: PlannerView
    /// Container of the AI panel (composer + proposals); shown with `aiOpen`.
    let aiPanel = NSView()
    let today = OrganizerButton("Ir a hoy", kind: .bordered)
    let previous = OrganizerButton("‹", kind: .arrow)
    let next = OrganizerButton("›", kind: .arrow)
    let title = OrganizerTitle()
    let segments = OrganizerSegments()
    let status = OrganizerButton("Al día", kind: .status)
    let search = OrganizerButton("Buscar o crear", kind: .bordered)
    let skip = OrganizerButton("Saltar hoy", kind: .bordered)
    let talk = OrganizerButton("Hablar con la IA", kind: .primary)
    let hide = OrganizerButton("Ocultar IA", kind: .outlined)
    let detailBox = OrganizerStatusDetail()
    /// The sync detail as text (VoiceOver and checks).
    var detail: String { detailBox.lines.map(\.text).joined(separator: "\n") }
    /// Calendar editing surfaces (start choice, editor) float above the organizer while they are open.
    var overlay: NSView? { didSet { oldValue?.removeFromSuperview(); if let overlay { addSubview(overlay) }; needsLayout = true } }
    var overlayVisible: () -> Bool = { false }
    /// Offscreen renders draw the window buttons the real title bar shows in this band.
    var drawsWindowButtons = false { didSet { needsDisplay = true } }

    var aiOpen = false { didSet { aiPanel.isHidden = !aiOpen; applyBar(); needsLayout = true; needsDisplay = true } }
    /// The open conversation is the Cierre: planner on the left, the conversation centred, no tasks column.
    var closing = false { didSet { applyBar(); needsLayout = true; needsDisplay = true } }
    var layoutKind: Layout { !aiOpen ? .plain : closing ? .closing : .aside }
    var detailOpen = false {
        didSet {
            detailBox.isHidden = !detailOpen
            if detailOpen, subviews.last !== detailBox { addSubview(detailBox, positioned: .above, relativeTo: nil) }
            needsLayout = true
        }
    }
    /// «Cerrar el día» is offered: the primary button closes the day (with a dot) and «Saltar hoy» appears.
    var closeDayOpen = false { didSet { if closeDayOpen != oldValue { applyBar() } } }

    var onTalk: () -> Void = {}
    var onSkip: () -> Void = {}
    var onHide: () -> Void = {}
    var onSearch: () -> Void = {}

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
        talk.handler = { [weak self] in self?.onTalk() }
        skip.handler = { [weak self] in self?.onSkip() }
        hide.handler = { [weak self] in self?.onHide() }
        search.handler = { [weak self] in self?.onSearch() }
        search.shortcut = "⌘K"; search.spoken = "Buscar o crear, Comando K"
        status.handler = { [weak self] in self?.detailOpen.toggle() }
        status.dot = OrganizerStyle.ok
        previous.spoken = "Anterior"; next.spoken = "Siguiente"
        today.handler = { [weak planner] in planner?.goToToday() }
        previous.handler = { [weak planner] in planner?.step(-1) }
        next.handler = { [weak planner] in planner?.step(1) }
        segments.onSelect = { [weak planner] mode in planner?.select(mode) }
        detailBox.isHidden = true
        aiPanel.isHidden = true; aiPanel.wantsLayer = true; aiPanel.layer?.backgroundColor = OrganizerStyle.panel.cgColor
        for view in [column, planner, aiPanel, today, previous, next, title, segments, status, search, skip, talk, hide, detailBox] as [NSView] {
            addSubview(view)
        }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Organizador")
        applyBar()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// Which controls the bar holds: Main (closed), Planificar/Replanificar/Bandeja (aside) or Cierre.
    private func applyBar() {
        let kind = layoutKind
        for view in [today, previous, next] as [NSView] { view.isHidden = kind == .closing }
        segments.isHidden = kind != .plain; status.isHidden = kind != .plain
        talk.isHidden = kind != .plain; hide.isHidden = kind == .plain
        skip.isHidden = !closeDayOpen || kind == .aside
        talk.title = closeDayOpen ? "Cerrar el día" : "Hablar con la IA"
        talk.dot = closeDayOpen ? OrganizerStyle.closeDot : nil
        needsLayout = true
    }

    func setStatus(_ title: String, tone: OrganizerStatusLine.Tone, detail lines: [OrganizerStatusLine]) {
        status.title = title; status.warning = tone == .error
        status.dot = OrganizerStatusDetail.color(tone)
        detailBox.lines = lines
        let text = lines.map(\.text).joined(separator: ". ")
        status.setAccessibilityHelp(text); status.toolTip = lines.map(\.text).joined(separator: "\n")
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
        let top = Self.barHeight + 1, height = max(0, bounds.height - top)
        switch layoutKind {
        case .plain:
            column.isHidden = false; planner.isHidden = false
            column.frame = NSRect(x: 0, y: top, width: Self.columnWidth, height: height)
            planner.frame = NSRect(x: Self.columnWidth, y: top, width: max(0, bounds.width - Self.columnWidth), height: height)
        case .aside:
            column.isHidden = false
            column.frame = NSRect(x: 0, y: top, width: Self.columnWidth, height: height)
            let aside = NSRect(x: bounds.width - Self.asideWidth, y: top, width: Self.asideWidth, height: height)
            if bounds.width < Self.compactWidth {
                planner.isHidden = true
                aiPanel.frame = NSRect(x: Self.columnWidth, y: top, width: max(0, bounds.width - Self.columnWidth), height: height)
            } else {
                planner.isHidden = false
                planner.frame = NSRect(x: Self.columnWidth, y: top, width: max(0, aside.minX - 1 - Self.columnWidth), height: height)
                aiPanel.frame = aside
            }
        case .closing:
            column.isHidden = true; planner.isHidden = false
            planner.frame = NSRect(x: 0, y: top, width: Self.closingPlannerWidth, height: height)
            aiPanel.frame = NSRect(x: Self.closingPlannerWidth + 1, y: top, width: max(0, bounds.width - Self.closingPlannerWidth - 1), height: height)
        }
        aiPanel.subviews.first?.frame = aiPanel.bounds
        let width: CGFloat = 340, shadow = OrganizerStatusDetail.shadow
        let detailHeight = detailBox.height(width: width)
        detailBox.frame = NSRect(x: min(bounds.width - 16, status.frame.maxX) - width - shadow, y: Self.barHeight + 6 - shadow,
                                 width: width + 2 * shadow, height: detailHeight)
        overlay?.frame = bounds
    }

    /// Flex row: padding 16, gap 10, window buttons (3 × 12 + 14), then the left group, a spacer, the right group.
    private func layoutBar() {
        let bar = Self.barHeight, gap: CGFloat = 10
        func place(_ view: NSView, x: CGFloat, visual: NSSize, hit: NSSize) -> CGFloat {
            view.frame = NSRect(x: x - (hit.width - visual.width) / 2, y: ((bar - hit.height) / 2), width: hit.width, height: hit.height)
            return x + visual.width
        }
        var x: CGFloat = 16 + 12 + gap + 12 + gap + 12 + 14 + gap
        for button in [today, previous, next] where !button.isHidden {
            x = place(button, x: x, visual: button.visualSize, hit: button.intrinsicContentSize) + gap
        }
        let titleLeft = x
        var right = bounds.width - 16
        for view in [hide, talk, skip, search, status] where !view.isHidden {
            let visual = view.visualSize, hit = view.intrinsicContentSize
            right -= visual.width
            _ = place(view, x: right, visual: visual, hit: hit)
            right -= gap
        }
        if !segments.isHidden {
            let visual = segments.visualSize
            right -= visual.width
            segments.frame = NSRect(x: right, y: (bar - segments.intrinsicContentSize.height) / 2, width: visual.width, height: segments.intrinsicContentSize.height)
            right -= gap
        }
        let lineHeight = ceil(OrganizerStyle.lineHeight(OrganizerTitle.font))
        title.frame = NSRect(x: titleLeft, y: (bar - lineHeight) / 2, width: max(0, min(title.textWidth + 2, right - titleLeft)), height: lineHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        OrganizerStyle.white.setFill(); bounds.fill()
        OrganizerStyle.bar.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: Self.barHeight).fill()
        OrganizerStyle.line.setFill(); NSRect(x: 0, y: Self.barHeight, width: bounds.width, height: 1).fill()
        if drawsWindowButtons {
            for (index, color) in OrganizerStyle.windowButtons.enumerated() {
                color.setFill(); NSBezierPath(ovalIn: NSRect(x: 16 + CGFloat(index) * 22, y: 20, width: 12, height: 12)).fill()
            }
        }
        let top = Self.barHeight + 1
        switch layoutKind {
        case .aside where !planner.isHidden:
            OrganizerStyle.line.setFill(); NSRect(x: aiPanel.frame.minX - 1, y: top, width: 1, height: bounds.height - top).fill()
        case .closing:
            OrganizerStyle.line.setFill(); NSRect(x: planner.frame.maxX, y: top, width: 1, height: bounds.height - top).fill()
        default: break
        }
    }

    override func accessibilityChildren() -> [Any]? {
        let bar: [NSView] = [today, previous, next, title, segments, status, search, skip, talk, hide].filter { !$0.isHidden }
        let body: [NSView] = [column, planner, aiPanel, detailBox].filter { !$0.isHidden }
        return bar + body
    }
}
