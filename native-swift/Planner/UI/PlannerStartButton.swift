import AppKit
import MotionSystem

/// The block's round control beside its hours: ▶ «Empezar bloque», ■ «Terminar bloque» where the running block has no
/// room for its pills, and ↻ «Reanudar bloque» on a finished one while its hours last (un bloque = una sesión). A press
/// that drags (4 px or more) is handed to the grid, which moves the block; a click without drag runs it.
final class PlannerStartButton: SpokenButton {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    enum Mode { case start, finish, resume }
    var mode = Mode.start { didSet { if mode != oldValue { needsDisplay = true; refreshLabels() } } }
    /// The block's session runs: ■ finishes it.
    var running: Bool { mode == .finish }
    /// Not hovered: only the quiet disc is drawn (no ring) and only the disc takes the click, so the rest of the box
    /// can still be grabbed to move it.
    var resting = false { didSet { if resting != oldValue { needsDisplay = true } } }
    var handler: () -> Void = {}
    static let startLabel = "Empezar bloque", finishLabel = "Terminar bloque", resumeLabel = "Reanudar bloque"
    /// The drawn disc, the square hit area around it, and the travel that turns a press into a move.
    static let disc: CGFloat = 22, hit: CGFloat = 26, dragThreshold: CGFloat = 4
    override var acceptsFirstResponder: Bool { false }
    private(set) var feedback: ControlFeedback!
    /// The press while it may still become a drag; `handedOff` once the grid owns the gesture.
    private var down: NSEvent?
    private(set) var handedOff = false
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; target = self; action = #selector(invoke); focusRingType = .none
        feedback = ControlFeedback(self)
        refreshLabels()
    }
    required init?(coder: NSCoder) { fatalError() }
    var label: String {
        switch mode { case .start: Self.startLabel; case .finish: Self.finishLabel; case .resume: Self.resumeLabel }
    }
    func refreshLabels() { toolTip = label; setAccessibilityLabel(toolTip) }
    @objc func invoke() { handler() }
    // No NSButton tracking loop (it would swallow the drag): the press is followed here.
    override func mouseDown(with event: NSEvent) { down = event; handedOff = false; feedback.press(true) }
    override func mouseDragged(with event: NSEvent) {
        guard let down else { return }
        if !handedOff {
            let dx = event.locationInWindow.x - down.locationInWindow.x, dy = event.locationInWindow.y - down.locationInWindow.y
            guard hypot(dx, dy) >= Self.dragThreshold else { return }
            handedOff = true; feedback.press(false)
            nextResponder?.mouseDown(with: down)
        }
        nextResponder?.mouseDragged(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        feedback.press(false)
        let pressed = down != nil, handed = handedOff
        down = nil; handedOff = false
        if handed { nextResponder?.mouseUp(with: event); return }
        if pressed, bounds.contains(convert(event.locationInWindow, from: nil)) { invoke() }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard resting, !isHidden, let superview else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        return discRect.insetBy(dx: -2, dy: -2).contains(local) ? self : nil
    }
    /// The disc's size: 20 px, smaller in a box too short for it (a 15-min block), so it never crosses the outline.
    var discSize = PlannerStartButton.disc { didSet { if discSize != oldValue { needsDisplay = true } } }
    /// The disc, centred in the hit area.
    var discRect: NSRect { NSRect(x: (bounds.width - discSize) / 2, y: (bounds.height - discSize) / 2, width: discSize, height: discSize) }
    override func draw(_ dirtyRect: NSRect) {
        let disc = discRect, k = discSize / Self.disc
        let shape = NSBezierPath(ovalIn: disc)
        palette.startFill.setFill(); shape.fill(); feedback.fill(shape, .primary)
        let symbol = switch mode { case .start: "play.fill"; case .finish: "stop.fill"; case .resume: "arrow.clockwise" }
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10 * k, weight: .bold).applying(.init(paletteColors: [palette.startGlyph]))) else { return }
        // ▶ looks centred a hair right of the middle.
        glyph.draw(in: NSRect(x: disc.midX - glyph.size.width / 2 + (mode == .start ? 0.75 : 0), y: disc.midY - glyph.size.height / 2, width: glyph.size.width, height: glyph.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
