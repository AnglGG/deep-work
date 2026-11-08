import AppKit
import TasksUI
import PlannerUI

/// Colours of the organizer's own chrome (bar and status detail); the column, planner and AI panel draw themselves.
struct OrganizerStyle {
    var dark: Bool
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF)/255, green: CGFloat(hex >> 8 & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
    var background: NSColor { Self.rgb(dark ? 0x111111 : 0xFAFAFA) }
    var foreground: NSColor { Self.rgb(dark ? 0xEDEDED : 0x161616) }
    var muted: NSColor { Self.rgb(dark ? 0xAAAAAA : 0x616161) }
    var line: NSColor { Self.rgb(dark ? 0x2A2A2A : 0xE6E6E6) }
    var pill: NSColor { Self.rgb(dark ? 0x222222 : 0xECECEC) }
    var panel: NSColor { Self.rgb(dark ? 0x171717 : 0xFFFFFF) }
    var dot: NSColor { Self.rgb(0x6F86E3) }
    var danger: NSColor { Self.rgb(dark ? 0xF08A7E : 0xB3261E) }
}

/// Pill button of the organizer bar; the title says what it does.
final class OrganizerButton: NSControl {
    var title: String { didSet { setAccessibilityLabel(title); needsDisplay = true } }
    var style: OrganizerStyle { didSet { needsDisplay = true } }
    var prominent = false { didSet { needsDisplay = true } }
    var dot = false { didSet { needsDisplay = true } }
    var warning = false { didSet { needsDisplay = true } }
    var handler: () -> Void
    private var pressed = false
    init(title: String, style: OrganizerStyle, handler: @escaping () -> Void) {
        self.title = title; self.style = style; self.handler = handler
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    var titleFont: NSFont { .systemFont(ofSize: 12, weight: .medium) }
    var preferredWidth: CGFloat { ceil((title as NSString).size(withAttributes: [.font: titleFont]).width) + (dot ? 34 : 24) }
    override func draw(_ dirtyRect: NSRect) {
        let fill = prominent ? style.foreground : style.pill
        (pressed ? fill.withAlphaComponent(0.8) : fill).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        var x: CGFloat = 12
        if dot {
            (warning ? style.danger : style.dot).setFill()
            NSBezierPath(ovalIn: NSRect(x: 12, y: bounds.midY - 3, width: 6, height: 6)).fill(); x = 22
        }
        let color = prominent ? style.background : (warning ? style.danger : style.foreground)
        let size = (title as NSString).size(withAttributes: [.font: titleFont])
        (title as NSString).draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2), withAttributes: [.font: titleFont, .foregroundColor: color])
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2 - 1, yRadius: bounds.height / 2 - 1)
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

/// The organizer window content: bar, tasks column on the left, the planner as protagonist and the AI panel in
/// the same window. Pure layout; the composition sets values and handles every callback.
final class OrganizerScreen: NSView {
    let column: TaskColumnView
    let planner: PlannerView
    /// Container of the AI panel (composer + proposals); shown with `aiOpen`.
    let aiPanel = NSView()
    let talk: OrganizerButton
    let status: OrganizerButton
    let detail = NSTextField(wrappingLabelWithString: "")
    /// Floating card holding the per-origin detail under «Al día».
    let detailBox = NSBox()
    /// Calendar editing surfaces (start choice, editor) float above the organizer while they are open.
    var overlay: NSView? { didSet { oldValue?.removeFromSuperview(); if let overlay { addSubview(overlay) }; needsLayout = true } }
    var overlayVisible: () -> Bool = { false }
    private(set) var style: OrganizerStyle
    var aiOpen = false { didSet { aiPanel.isHidden = !aiOpen; needsLayout = true } }
    var detailOpen = false {
        didSet {
            detailBox.isHidden = !detailOpen
            if detailOpen, subviews.last !== detailBox { addSubview(detailBox, positioned: .above, relativeTo: nil) }
            needsLayout = true
        }
    }
    /// Shows the calendar editor above everything while it is open.
    func refreshOverlay() {
        guard let overlay else { return }
        overlay.isHidden = !overlayVisible()
        if !overlay.isHidden, subviews.last !== overlay { addSubview(overlay, positioned: .above, relativeTo: nil) }
    }
    var onTalk: () -> Void = {}
    var onSkip: () -> Void = {}
    /// «Cerrar el día» is offered: the talk button closes the day (with a dot) and «Saltar hoy» appears.
    var closeDayOpen = false {
        didSet {
            guard closeDayOpen != oldValue else { return }
            talk.title = closeDayOpen ? "Cerrar el día" : "Hablar con la IA"; talk.dot = closeDayOpen
            skip.isHidden = !closeDayOpen; needsLayout = true
        }
    }
    let skip: OrganizerButton

    init(column: TaskColumnView, planner: PlannerView, dark: Bool) {
        self.column = column; self.planner = planner; style = OrganizerStyle(dark: dark)
        talk = OrganizerButton(title: "Hablar con la IA", style: style) {}
        status = OrganizerButton(title: "Al día", style: style) {}
        skip = OrganizerButton(title: "Saltar hoy", style: style) {}
        super.init(frame: NSRect(x: 0, y: 0, width: 1100, height: 720))
        talk.handler = { [weak self] in self?.onTalk() }
        skip.handler = { [weak self] in self?.onSkip() }; skip.isHidden = true
        status.handler = { [weak self] in self?.detailOpen.toggle() }
        status.dot = true
        detail.font = .systemFont(ofSize: 12); detail.isSelectable = true
        detail.setAccessibilityLabel("Detalle por origen")
        detailBox.boxType = .custom; detailBox.cornerRadius = 10; detailBox.borderWidth = 1; detailBox.titlePosition = .noTitle
        detailBox.contentViewMargins = NSSize(width: 12, height: 10); detailBox.isHidden = true
        detailBox.contentView?.addSubview(detail)
        aiPanel.isHidden = true; aiPanel.wantsLayer = true
        for view in [column, planner, aiPanel, talk, skip, status, detailBox] as [NSView] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Organizador")
        applyStyle()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func setDark(_ dark: Bool) {
        style.dark = dark; column.setDark(dark); planner.setDark(dark); applyStyle()
    }
    private func applyStyle() {
        talk.style = style; skip.style = style; status.style = style
        detail.textColor = style.foreground; detail.drawsBackground = false
        detailBox.fillColor = style.panel; detailBox.borderColor = style.line
        aiPanel.layer?.backgroundColor = style.background.cgColor
        needsDisplay = true
    }

    func setStatus(_ title: String, warning: Bool, detail lines: [String]) {
        status.title = title; status.warning = warning
        detail.stringValue = lines.joined(separator: "\n")
        status.setAccessibilityHelp(lines.joined(separator: ". "))
        status.toolTip = lines.joined(separator: "\n")
        needsLayout = true
    }

    /// Bands of the shell chrome this view must leave free (the shell draws them on top).
    var chrome: (header: CGFloat, footer: CGFloat) {
        let compact = bounds.height <= 580
        return (compact ? 36 : 52, compact ? 48 : 56)
    }
    static let compactWidth: CGFloat = 1000

    override func layout() {
        super.layout()
        let (header, footer) = chrome
        let compactHeight = bounds.height <= 580, compact = bounds.width < Self.compactWidth
        let barHeight: CGFloat = compactHeight ? 34 : 40, inset: CGFloat = 16
        talk.frame = NSRect(x: inset, y: header + (barHeight - 28) / 2, width: talk.preferredWidth, height: 28)
        skip.frame = NSRect(x: talk.frame.maxX + 8, y: talk.frame.minY, width: skip.preferredWidth, height: 28)
        let statusWidth = min(status.preferredWidth, bounds.width / 2)
        status.frame = NSRect(x: bounds.width - inset - statusWidth, y: talk.frame.minY, width: statusWidth, height: 28)
        let top = header + barHeight, height = max(0, bounds.height - top - footer)
        let columnWidth: CGFloat = bounds.width < 760 ? 220 : (compact ? 260 : 300)
        column.frame = NSRect(x: 0, y: top, width: columnWidth, height: height)
        let rest = NSRect(x: columnWidth + 1, y: top, width: max(0, bounds.width - columnWidth - 1), height: height)
        if aiOpen && compact {
            aiPanel.frame = rest; planner.isHidden = true
        } else if aiOpen {
            let panel = min(400, max(340, rest.width * 0.34))
            planner.isHidden = false
            planner.frame = NSRect(x: rest.minX, y: top, width: rest.width - panel - 1, height: height)
            aiPanel.frame = NSRect(x: rest.maxX - panel, y: top, width: panel, height: height)
        } else {
            planner.isHidden = false; planner.frame = rest
        }
        aiPanel.subviews.first?.frame = aiPanel.bounds
        let detailWidth = min(340, bounds.width - 2 * inset), textWidth = detailWidth - 24
        let detailHeight = detail.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textWidth, height: 400)).height ?? 40
        detailBox.frame = NSRect(x: bounds.width - inset - detailWidth, y: status.frame.maxY + 6, width: detailWidth, height: detailHeight + 22)
        detail.frame = NSRect(x: 0, y: 0, width: textWidth, height: detailHeight)
        overlay?.frame = bounds
    }

    override func draw(_ dirtyRect: NSRect) {
        style.background.setFill(); bounds.fill()
        let (header, footer) = chrome, barHeight: CGFloat = bounds.height <= 580 ? 34 : 40
        style.line.setFill()
        NSRect(x: 0, y: header + barHeight - 1, width: bounds.width, height: 1).fill()
        NSRect(x: column.frame.maxX, y: header + barHeight, width: 1, height: max(0, bounds.height - header - barHeight - footer)).fill()
        if aiOpen && !planner.isHidden { NSRect(x: aiPanel.frame.minX - 1, y: aiPanel.frame.minY, width: 1, height: aiPanel.frame.height).fill() }
        NSRect(x: 0, y: bounds.height - footer, width: bounds.width, height: 1).fill()
    }
}
