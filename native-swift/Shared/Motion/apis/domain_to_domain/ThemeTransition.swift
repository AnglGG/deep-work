import AppKit
import QuartzCore

/// The light ↔ dark change of a window (TemaTransicion storyboard). The window as it was drawn is held as an image
/// above the content while the content switches theme underneath; then a circle opens in that image from the theme
/// button to the farthest corner (420 ms from 30 ms, cubic-bezier(.22, 1, .36, 1)), so the new theme spreads from
/// the button. A change that comes from the system fades the image out in 200 ms; under Reduce Motion every change
/// is a 150 ms fade. A new change while one runs ends the running one at once and starts from what is on screen.
/// Hidden windows (headless renders) change at once.
public final class ThemeTransition {
    public static let circleDelay = 0.03
    public static let circleDuration = 0.42
    public static let total = 0.45
    public static let systemFade = 0.2
    public static let reducedFade = 0.15
    public static let circleTiming = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)

    /// The image of the old theme while it leaves; nil at rest.
    public private(set) weak var cover: NSView?
    public var running: Bool { cover != nil }
    /// Runs once the old theme has fully left (also when a newer change ends it).
    public var onFinish: () -> Void = {}
    private var token = 0

    public init() {}

    /// Distance from `origin` to the farthest corner of `bounds`: the circle's final radius.
    public static func radius(from origin: NSPoint, in bounds: NSRect) -> CGFloat {
        let corners = [NSPoint(x: bounds.minX, y: bounds.minY), NSPoint(x: bounds.maxX, y: bounds.minY),
                       NSPoint(x: bounds.minX, y: bounds.maxY), NSPoint(x: bounds.maxX, y: bounds.maxY)]
        return corners.map { hypot($0.x - origin.x, $0.y - origin.y) }.max() ?? 0
    }

    /// The button's change: holds `view` as drawn, runs `change`, then opens the circle from `origin` (in `view`).
    public func reveal(_ view: NSView, from origin: NSPoint, change: () -> Void) {
        finish()
        guard Motion.policy.visible(view) else { change(); return }
        if Motion.reduced { fade(view, duration: Self.reducedFade, change: change); return }
        guard let cover = hold(view) else { change(); return }
        change()
        view.displayIfNeeded()
        let local = cover.convert(origin, from: view), bounds = cover.bounds
        let mask = CAShapeLayer()
        mask.frame = bounds; mask.fillRule = .evenOdd
        let end = Self.radius(from: local, in: bounds)
        func hole(_ radius: CGFloat) -> CGPath {
            let path = CGMutablePath(); path.addRect(bounds)
            path.addEllipse(in: CGRect(x: local.x - radius, y: local.y - radius, width: radius * 2, height: radius * 2))
            return path
        }
        cover.layer?.mask = mask
        let token = self.token
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak cover] in self?.end(cover, token: token) }
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = hole(0); grow.toValue = hole(end)
        grow.beginTime = mask.convertTime(CACurrentMediaTime(), from: nil) + Self.circleDelay
        grow.duration = Self.circleDuration; grow.timingFunction = Self.circleTiming; grow.fillMode = .backwards
        mask.path = hole(end)
        mask.add(grow, forKey: "theme-circle")
        CATransaction.commit()
        Motion.track(mask, key: "theme-circle")
    }

    /// A change from the system (200 ms) or under Reduce Motion (150 ms): the old theme fades out.
    public func fade(_ view: NSView, duration: Double = ThemeTransition.systemFade, change: () -> Void) {
        finish()
        guard Motion.policy.visible(view), let cover = hold(view) else { change(); return }
        change()
        view.displayIfNeeded()
        guard let layer = cover.layer else { end(cover, token: token); return }
        let token = self.token
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak cover] in self?.end(cover, token: token) }
        let out = CABasicAnimation(keyPath: "opacity")
        out.fromValue = 1; out.toValue = 0; out.duration = duration
        out.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.opacity = 0
        layer.add(out, forKey: "theme-fade")
        CATransaction.commit()
        Motion.track(layer, key: "theme-fade")
    }

    /// A change the system has already applied (the window redraws with it on its next display): the content
    /// crossfades from what is drawn, 200 ms (150 ms under Reduce Motion).
    public func crossfade(_ view: NSView) {
        finish()
        guard Motion.policy.visible(view), let layer = view.layer else { return }
        let fade = CATransition()
        fade.type = .fade; fade.duration = Motion.reduced ? Self.reducedFade : Self.systemFade
        // Core Animation files every transition under `kCATransition`, whatever key it is given.
        layer.add(fade, forKey: kCATransition)
        Motion.track(layer, key: kCATransition)
    }

    /// Ends the running change at once: the new theme is what remains.
    public func finish() {
        guard let cover else { return }
        end(cover, token: token)
    }

    private func hold(_ view: NSView) -> NSView? {
        guard view.bounds.width > 0, view.bounds.height > 0, Motion.capturable(view),
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: image)
        let cover = ThemeCover(frame: view.bounds)
        cover.wantsLayer = true
        cover.layer?.contents = image.cgImage
        cover.layer?.contentsGravity = .resize
        view.addSubview(cover, positioned: .above, relativeTo: nil)
        self.cover = cover
        return cover
    }

    private func end(_ cover: NSView?, token: Int) {
        guard token == self.token else { return }
        self.token += 1
        cover?.removeFromSuperview()
        if self.cover === cover { self.cover = nil }
        onFinish()
    }
}

/// The image of the old theme: it never takes clicks, so pressing the button again during the change works.
final class ThemeCover: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { false }
}
