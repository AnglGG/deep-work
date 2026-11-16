import AppKit

public final class ShellNotchView: NSView {
    public var state: ShellNotchState { didSet { needsLayout = true; needsDisplay = true } }
    public var sound = ShellSoundPresentation() { didSet {
        guard oldValue != sound else { return }
        updateSoundControls(rebuildMenu: oldValue.source != sound.source || oldValue.title != sound.title || oldValue.tracks != sound.tracks
            || oldValue.youtube != sound.youtube || oldValue.youtubeID != sound.youtubeID)
        needsLayout = true
    } }
    public var geometryChanged: () -> Void = {}
    /// "No es trabajo" on the nudge. Opening Deep Work goes through the regular `.show` intention.
    public var snoozeNudge: () -> Void = {}
    public var openedFromNudge: () -> Void = {}
    /// The host notice's two answers: open it (click on the wings) and fold it (right-wing button).
    public var openNotice: () -> Void = {}
    public var foldNotice: () -> Void = {}
    let action: (ShellAction) -> Void
    var buttons: [String: NSButton] = [:]
    var handlers: [NotchHandler] = []
    let volume = NSSlider()
    let source = NSPopUpButton()
    var tracking: NSTrackingArea?
    public override var isFlipped: Bool { true }
    public init(state: ShellNotchState, action: @escaping (ShellAction) -> Void) {
        self.state = state; self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: state.width, height: state.height))
        buildControls(); updateSoundControls()
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    public override func layout() { super.layout(); layoutControls() }
    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    public override func mouseEntered(with event: NSEvent) { state.hover(true); geometryChanged() }
    public override func mouseExited(with event: NSEvent) { state.hover(false); geometryChanged() }
    public override func mouseDown(with event: NSEvent) {
        if state.shown && state.nudging && state.notice != nil { openNotice() }
        else if state.shown && state.nudging { openedFromNudge(); action(.show) }
        else if state.presentation.phase == "finished" { action(.show) }
    }
    public override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        let radius: CGFloat = state.isOpen ? 28 : 12
        let path = NSBezierPath()
        path.move(to: .zero); path.line(to: NSPoint(x: bounds.width, y: 0))
        path.line(to: NSPoint(x: bounds.width, y: bounds.height - radius))
        path.curve(to: NSPoint(x: bounds.width - radius, y: bounds.height), controlPoint1: NSPoint(x: bounds.width, y: bounds.height), controlPoint2: NSPoint(x: bounds.width, y: bounds.height))
        path.line(to: NSPoint(x: radius, y: bounds.height))
        path.curve(to: NSPoint(x: 0, y: bounds.height - radius), controlPoint1: NSPoint(x: 0, y: bounds.height), controlPoint2: NSPoint(x: 0, y: bounds.height))
        path.close(); path.fill()
        guard state.shown else { return }
        let p = state.presentation
        if state.nudging {
            // Left wing: the question. Right wing: the "No es trabajo" button (see layoutControls).
            drawText(state.notice ?? "¿Qué estás haciendo?", rect: NSRect(x: 14, y: (bounds.height - 16) / 2, width: ShellNotchState.nudgeWing - 18, height: 18), size: 12)
        } else if !state.isOpen && p.phase != "finished" {
            // Left wing: the task. Right wing: «10 / 60 min», or the break's countdown.
            let wing = ShellNotchState.sessionWing, y = (bounds.height - 16) / 2
            let right = (p.phase == "paused" && p.rest == nil ? "Ⅱ " : "") + (p.rest ?? (p.progressMinutes.isEmpty ? p.clock : p.progressMinutes))
            let extra = CGFloat(state.unopenedWing)
            drawText(p.objective, rect: NSRect(x: 14, y: y, width: wing - 20 + extra, height: 18), size: 12)
            drawText(right, rect: NSRect(x: bounds.width - wing - extra + 6, y: y, width: wing - 20, height: 18), size: 12, secondary: p.rest != nil, right: true, monospaced: true)
            if let unopened = state.unopenedText {
                // Warm, as T3's own unread: a dot and the count, never the threads themselves.
                let x = bounds.width - extra - 8
                Self.unopenedColor.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: bounds.height / 2 - 3, width: 6, height: 6)).fill()
                drawText(unopened, rect: NSRect(x: x + 10, y: y, width: extra - 4, height: 18), size: 12, color: Self.unopenedColor)
            }
        } else if !state.isOpen {
            let width = state.clockWidth
            let x = state.notchWidth > 0 ? bounds.width - width : (bounds.width - width) / 2
            if p.phase == "finished" {
                drawText("✓", rect: NSRect(x: 0, y: (bounds.height - 16) / 2, width: width, height: 18), size: 10, centered: true)
            }
            let text = p.phase == "finished" ? p.worked : (p.phase == "paused" ? "Ⅱ " : "") + p.clock
            drawText(text, rect: NSRect(x: x, y: (bounds.height - 16) / 2, width: width, height: 18), size: 13, centered: true, monospaced: true)
        } else {
            drawText(p.clock, rect: NSRect(x: 22, y: state.notchHeight + 28, width: 78, height: 23), size: 17, centered: true, monospaced: true)
            drawText(p.phase == "paused" ? "en pausa" : p.mode == "stopwatch" ? "llevas" : "quedan",
                rect: NSRect(x: 22, y: state.notchHeight + 52, width: 78, height: 15), size: 8.5, secondary: true, centered: true)
            drawText(p.objective, rect: NSRect(x: 118, y: state.notchHeight + 4, width: bounds.width - 140, height: 19), size: 13)
            drawText(p.rest.map { "Descanso · " + $0 } ?? (p.progress.isEmpty ? "Llevas " + p.worked : p.progress),
                rect: NSRect(x: 118, y: state.notchHeight + 28, width: bounds.width - 140, height: 17), size: 11, secondary: true, monospaced: p.rest == nil)
        }
    }
    /// The dark warning text (`--warnText` of the dark theme): the notch is always black.
    static let unopenedColor = NSColor(srgbRed: 0xE5 / 255.0, green: 0xAC / 255.0, blue: 0x62 / 255.0, alpha: 1)
    func drawText(_ text: String, rect: NSRect, size: CGFloat, secondary: Bool = false, centered: Bool = false, right: Bool = false, monospaced: Bool = false,
                  color: NSColor? = nil) {
        let style = NSMutableParagraphStyle(); style.alignment = centered ? .center : right ? .right : .left; style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [.font: monospaced ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium) : NSFont.systemFont(ofSize: size, weight: .medium),
            .foregroundColor: color ?? NSColor.white.withAlphaComponent(secondary ? 0.6 : 1), .paragraphStyle: style])
    }
}
