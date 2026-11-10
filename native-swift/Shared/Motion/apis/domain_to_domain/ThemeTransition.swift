import AppKit
import QuartzCore

/// The light ↔ dark change of a window, as macOS does it: a Core Animation crossfade of the content that the render
/// server draws from what is on screen to the new theme (200 ms, 150 ms under Reduce Motion), with no copy of the
/// window on the CPU. A new change while one runs fades again from what is drawn. Hidden windows change at once.
public final class ThemeTransition {
    /// The theme button's own press and icon morph (TemaTransicion storyboard).
    public static let total = 0.45
    public static let systemFade = 0.2
    public static let reducedFade = 0.15

    public init() {}

    /// Crossfades `view` into the theme applied in this same turn (or already applied by the system).
    public func crossfade(_ view: NSView) {
        guard Motion.policy.visible(view), let layer = view.layer else { return }
        let fade = CATransition()
        fade.type = .fade; fade.duration = Motion.reduced ? Self.reducedFade : Self.systemFade
        // Core Animation files every transition under `kCATransition`, whatever key it is given.
        layer.add(fade, forKey: kCATransition)
        Motion.track(layer, key: kCATransition)
    }
}
