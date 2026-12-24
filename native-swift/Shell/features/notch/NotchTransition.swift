import AppKit

// Presentation animation only. Session time is never driven by this animation.
final class NotchTransition: NSAnimation {
    static let spring = MotionSpring(response: 0.46, damping: 0.8)
    static let phaseSpring = MotionSpring(response: 0.5, damping: 0.6)
    let phaseChange: Bool
    weak var panel: NSPanel?
    let origin: NSRect
    let destination: NSRect
    let startAlpha: CGFloat
    let endAlpha: CGFloat
    /// AppKit stops advancing it while the display is off, and it still says it is moving.
    var began = ProcessInfo.processInfo.systemUptime
    static let grace = 0.5
    var overdue: Bool { ProcessInfo.processInfo.systemUptime - began > duration + Self.grace }
    /// Seconds already gone of an opening or a fold another spring began, and who hears the time of each frame.
    var before = 0.0, stepped: (Double) -> Void = { _ in }
    var elapsed: Double { before + Double(currentProgress) * duration }
    init(panel: NSPanel, destination: NSRect, alpha: CGFloat, phaseChange: Bool = false) {
        self.phaseChange = phaseChange
        self.panel = panel; origin = panel.frame; self.destination = destination
        startAlpha = panel.alphaValue; endAlpha = alpha
        super.init(duration: (phaseChange ? Self.phaseSpring : Self.spring).settlingDuration, animationCurve: .linear)
        animationBlockingMode = .nonblocking; frameRate = 60
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    /// The whole points a window can stand on, outwards on every side. AppKit rounds the origin down and the size up apart:
    /// asked for half a point (a camera housing of 179), the panel never was where it was sent, and one side trembled.
    static func whole(_ rect: NSRect) -> NSRect {
        let near = 0.01, x = (rect.minX + near).rounded(.down), y = (rect.minY + near).rounded(.down)
        return NSRect(x: x, y: y, width: (rect.maxX - near).rounded(.up) - x, height: (rect.maxY - near).rounded(.up) - y)
    }
    static func fraction(_ progress: Double, phaseChange: Bool = false) -> Double {
        if progress <= 0 { return 0 }
        if progress >= 1 { return 1 }
        let curve = phaseChange ? phaseSpring : spring
        return curve.value(at: progress * curve.settlingDuration)
    }
    override var currentProgress: NSAnimation.Progress {
        didSet {
            guard let panel else { return }
            let value = Self.fraction(Double(currentProgress), phaseChange: phaseChange)
            func interpolate(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * value }
            panel.setFrame(Self.whole(NSRect(x: interpolate(origin.minX, destination.minX), y: interpolate(origin.minY, destination.minY),
                width: max(1, interpolate(origin.width, destination.width)), height: max(1, interpolate(origin.height, destination.height)))), display: false)
            panel.contentView?.needsDisplay = true
            stepped(currentProgress >= 1 ? .infinity : elapsed)
            panel.alphaValue = startAlpha + (endAlpha - startAlpha) * min(1, max(0, value))
            if currentProgress >= 1 && endAlpha == 0 { panel.orderOut(nil) }
        }
    }
}
