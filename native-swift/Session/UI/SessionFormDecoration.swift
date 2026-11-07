import AppKit

/// Static form chrome as views: the track behind Temporizador/Cronómetro and the dots between the duration
/// presets. Being views, they leave and enter with their rows instead of popping in the screen's own drawing.
/// They are never hit-tested or announced.
final class SessionFormDecoration: NSView {
    enum Shape { case track, dots }
    let shape: Shape
    var dark = false { didSet { if dark != oldValue { needsDisplay = true } } }
    /// For `.dots`: the gaps (in this view's coordinates) where a dot is centred.
    var gaps: [NSRect] = [] { didSet { if gaps != oldValue { needsDisplay = true } } }
    static let trackOutset: CGFloat = 1
    init(_ shape: Shape) {
        self.shape = shape
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        switch shape {
        case .track:
            // Same path as before, with its stroke kept whole inside the view.
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: Self.trackOutset, dy: Self.trackOutset), xRadius: 18, yRadius: 18)
            SessionStyle.color(dark ? 0.14 : 0.97).setFill(); path.fill()
            SessionStyle.color(dark ? 0.18 : 0.93).setStroke(); path.stroke()
        case .dots:
            for gap in gaps {
                SessionStyle.text("·", in: gap, size: 11, color: SessionStyle.color(dark ? 0.667 : 0.38), centered: true)
            }
        }
    }
}

extension SessionScreen {
    /// Places the form chrome under the controls it belongs to; hidden whenever those controls are.
    func positionFormDecorations() {
        modeTrack.dark = dark; presetDots.dark = dark
        if let mode = buttons["timer"] {
            let outset = SessionFormDecoration.trackOutset
            modeTrack.frame = NSRect(x: mode.frame.minX, y: mode.frame.minY, width: mode.frame.width * 2, height: mode.frame.height)
                .insetBy(dx: -outset, dy: -outset)
            modeTrack.isHidden = mode.isHidden
        }
        if let first = buttons["25"], let second = buttons["50"], let third = buttons["90"] {
            let frame = NSRect(x: first.frame.maxX, y: first.frame.minY + 5, width: max(0, third.frame.minX - first.frame.maxX), height: 18)
            presetDots.frame = frame
            presetDots.gaps = [(first, second), (second, third)].map { pair in
                NSRect(x: pair.0.frame.maxX - frame.minX, y: 0, width: pair.1.frame.minX - pair.0.frame.maxX, height: 18)
            }
            presetDots.isHidden = first.isHidden
        }
    }
}
