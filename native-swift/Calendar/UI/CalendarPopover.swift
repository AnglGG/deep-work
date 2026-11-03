import AppKit
import QuartzCore

/// Presentation-only motion. The model frame and action identity change immediately.
class CalendarPopover: NSView {
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var animationVisible: (() -> Bool)?
    private(set) var presented = false
    private var generation = 0
    private var exitDirection: CGFloat = 8
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { presented ? super.hitTest(point) : nil }
    private var canAnimate: Bool { animationVisible?() ?? (window?.isVisible == true && !isHiddenOrHasHiddenAncestor) }

    func present(at target: NSRect, from anchor: NSRect?, changed: Bool = false) {
        let entering = !presented, previous = layer?.presentation()?.position ?? layer?.position
        let moved = frame != target, opacity = layer?.presentation()?.opacity ?? 1
        if !entering && !moved && !changed {
            if reduceMotion() { layer?.removeAnimation(forKey: "calendar-popover") }
            return
        }
        generation += 1; presented = true; setAccessibilityHidden(false)
        layer?.removeAnimation(forKey: "calendar-popover")
        CATransaction.begin(); CATransaction.setDisableActions(true)
        frame = target; isHidden = false; alphaValue = 1; layer?.opacity = 1
        CATransaction.commit()
        exitDirection = (anchor?.midY ?? target.maxY) >= target.midY ? 8 : -8
        guard canAnimate, let layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = entering ? 0 : min(opacity, changed ? 0.72 : 1); fade.toValue = 1
        var animations: [CAAnimation] = [fade]
        if !reduceMotion() {
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = entering ? CGPoint(x: layer.position.x, y: layer.position.y + exitDirection) : previous
            move.toValue = layer.position; animations.append(move)
        }
        animate(animations, duration: reduceMotion() ? 0.08 : entering ? 0.22 : 0.18)
    }

    func dismiss(animated: Bool = true, removing: Bool = false) {
        guard presented else { if removing { removeFromSuperview() }; return }
        generation += 1; let token = generation
        presented = false; setAccessibilityHidden(true)
        let opacity = layer?.presentation()?.opacity ?? 1
        let position = layer?.presentation()?.position ?? layer?.position
        layer?.removeAnimation(forKey: "calendar-popover")
        let duration = reduceMotion() ? 0.08 : 0.10
        let finish: () -> Void = { [weak self] in
            guard let self, generation == token else { return }
            isHidden = true; layer?.removeAnimation(forKey: "calendar-popover")
            if removing { removeFromSuperview() }
        }
        guard animated, canAnimate, let layer else { finish(); return }
        // Stay transparent when Core Animation finishes before main-thread cleanup.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.opacity = 0; CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = opacity; fade.toValue = 0
        var animations: [CAAnimation] = [fade]
        if !reduceMotion(), let position {
            let move = CABasicAnimation(keyPath: "position"); move.fromValue = position
            move.toValue = CGPoint(x: layer.position.x, y: layer.position.y + exitDirection)
            animations.append(move)
        }
        animate(animations, duration: duration)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: finish)
    }
    private func animate(_ animations: [CAAnimation], duration: TimeInterval) {
        let group = CAAnimationGroup(); group.animations = animations; group.duration = duration
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        layer?.add(group, forKey: "calendar-popover")
    }
}
