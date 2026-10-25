import AppKit

// Presentation animation only. Session time is never driven by this animation.
final class NotchTransition: NSAnimation {
    weak var panel: NSPanel?
    let origin: NSRect
    let destination: NSRect
    let startAlpha: CGFloat
    let endAlpha: CGFloat
    init(panel: NSPanel, destination: NSRect, alpha: CGFloat) {
        self.panel = panel; origin = panel.frame; self.destination = destination
        startAlpha = panel.alphaValue; endAlpha = alpha
        super.init(duration: destination.height > origin.height ? 0.22 : 0.16, animationCurve: .linear)
        animationBlockingMode = .nonblocking; frameRate = 60
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    static func fraction(_ progress: Double) -> Double {
        if progress <= 0 { return 0 }
        if progress >= 1 { return 1 }
        return 1 - pow(1 - progress, 3)
    }
    override var currentProgress: NSAnimation.Progress {
        didSet {
            guard let panel else { return }
            let value = Self.fraction(Double(currentProgress))
            func interpolate(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * value }
            panel.setFrame(NSRect(x: interpolate(origin.minX, destination.minX), y: interpolate(origin.minY, destination.minY),
                width: max(1, interpolate(origin.width, destination.width)), height: max(1, interpolate(origin.height, destination.height))), display: false)
            panel.contentView?.needsDisplay = true
            panel.alphaValue = startAlpha + (endAlpha - startAlpha) * min(1, max(0, value))
            if currentProgress >= 1 && endAlpha == 0 { panel.orderOut(nil) }
        }
    }
}
