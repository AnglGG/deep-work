import AppKit
import QuartzCore

/// One moving capsule; the buttons retain their immediate semantic selection and hit regions.
final class SessionModeHighlight: NSView {
    var dark = false { didSet { needsDisplay = true } }
    var reduceMotion: () -> Bool = { Motion.reduced }
    var animationVisible: () -> Bool = { false }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func move(to target: NSRect, animated: Bool) {
        if reduceMotion() { stopMotion() }
        // Retargets begin from the edges currently drawn, not from the last model frame.
        Motion.stretchIndicator(self, to: target, animated: animated && !reduceMotion() && animationVisible())
    }
    func stopMotion() { layer?.removeAnimation(forKey: "selection") }
    override func viewDidHide() { super.viewDidHide(); stopMotion() }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); stopMotion() }
    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = 0.5
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset),
            xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSGradient(starting: SessionStyle.color(dark ? 0.282 : 1),
            ending: SessionStyle.color(dark ? 0.208 : 0.953))?.draw(in: path, angle: 90)
        SessionStyle.color(dark ? 0.4 : 1).withAlphaComponent(dark ? 0.2 : 0.7).setStroke()
        path.stroke()
    }
}

extension SessionScreen {
    func positionModeHighlight(animated: Bool) {
        positionFormDecorations()
        kindHighlight.dark = dark
        kindHighlight.isHidden = buttons["deep"]?.isHidden ?? true
        if let button = buttons[preparedPreview?.kind ?? configuration.kind] { kindHighlight.move(to: button.frame, animated: animated) }
        modeHighlight.dark = dark
        modeHighlight.isHidden = buttons["timer"]?.isHidden ?? true
        if let button = buttons[dial.stopwatch ? "stopwatch" : "timer"] {
            modeHighlight.move(to: button.frame, animated: animated)
        }
    }
}
