import AppKit
import QuartzCore

/// Damped spring described like SwiftUI: perceptual response in seconds and damping fraction.
/// Presentation only: model values are always final before any animation is attached.
public struct MotionSpring: Equatable {
    public let response: Double
    public let damping: Double
    /// Time after which the response stays within 0.1 % of its target; computed once per spring.
    public let settlingDuration: Double
    public init(response: Double, damping: Double) {
        self.response = response; self.damping = damping
        settlingDuration = Self.settling(response: response, damping: damping)
    }

    /// Controls, indicators and digit swaps.
    public static let snappy = MotionSpring(response: 0.32, damping: 0.9)
    /// Layout moves and panels; same family as the notch spring.
    public static let smooth = MotionSpring(response: 0.46, damping: 0.86)
    /// Leading and trailing edges of a stretching selection indicator.
    public static let leading = MotionSpring(response: 0.26, damping: 0.9)
    public static let trailing = MotionSpring(response: 0.40, damping: 0.9)

    /// Step response from 0 to 1.
    public func value(at time: Double) -> Double { Self.step(time, response: response, damping: damping) }
    static func step(_ time: Double, response: Double, damping: Double) -> Double {
        guard time > 0 else { return 0 }
        let omega = 2 * Double.pi / response
        if damping >= 1 { return 1 - (1 + omega * time) * exp(-omega * time) }
        let damped = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * omega * time) * (cos(damped * time) + damping * omega / damped * sin(damped * time))
    }
    static func settling(response: Double, damping: Double) -> Double {
        var time = 0.05
        while time < 3 {
            if stride(from: time, through: time + 0.3, by: 0.01).allSatisfy({ abs(1 - step($0, response: response, damping: damping)) <= 0.001 }) { return time }
            time += 0.01
        }
        return 3
    }
    /// What is left of a displacement `start` released with `velocity` (units per second): the same spring,
    /// so a retarget mid-flight keeps the drawn speed instead of restarting from rest. With no velocity it is
    /// exactly `start * (1 - value(at:))`.
    public func displacement(at time: Double, from start: Double, velocity: Double) -> Double {
        guard time > 0 else { return start }
        let omega = 2 * Double.pi / response
        if damping >= 1 { return (start + (velocity + omega * start) * time) * exp(-omega * time) }
        let damped = omega * (1 - damping * damping).squareRoot()
        return exp(-damping * omega * time)
            * (start * cos(damped * time) + (velocity + damping * omega * start) / damped * sin(damped * time))
    }
    /// Rate of change of `displacement` (units per second).
    public func speed(at time: Double, from start: Double, velocity: Double) -> Double {
        guard time > 0 else { return velocity }
        let step = 0.0005
        return (displacement(at: time + step, from: start, velocity: velocity)
            - displacement(at: max(0, time - step), from: start, velocity: velocity)) / (time + step - max(0, time - step))
    }
    /// Evenly spaced progress samples over the settling duration; the last sample is exactly 1.
    public func samples(_ count: Int = 36) -> [Double] {
        let duration = settlingDuration
        return (0...count).map { $0 == count ? 1 : value(at: duration * Double($0) / Double(count)) }
    }
}

/// Injectable policy so harnesses can exercise motion in hidden windows and force Reduce Motion.
public struct MotionPolicy {
    public var reduceMotion: () -> Bool
    public var visible: (NSView) -> Bool
    public init(reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
                visible: @escaping (NSView) -> Bool = { view in
                    guard let window = view.window else { return false }
                    return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
                        && !view.isHiddenOrHasHiddenAncestor
                }) {
        self.reduceMotion = reduceMotion; self.visible = visible
    }
}

/// Presentation only, on the main thread. Ownership map of what runs on a layer:
/// - `revealKey` (entrance) owns the view's blur filter until its radius reaches 0 (a token-checked timer drops
///   it) or the entrance stops (`FilterCleanup`).
/// - `fadeKey` takes the blur over from an entrance it replaces: it clears the entrance's cleanup delegate first,
///   and `FadeBlurCleanup` drops the filter when it stops, unless a newer fade or entrance owns the view.
/// - An animation with `beginTime == 0` was added this turn and has drawn nothing; a future `beginTime` is a
///   delay not reached yet. Both count as unseen when something else takes over.
/// - `moves` / `stretches` hold the spring state of running slides and capsules so a retarget keeps the drawn
///   position and speed; ghosts (`MotionGhost`) are plain image layers with no filters that remove themselves.
/// - `settle` ends all of it at once (tab change, Reduce Motion, hidden window) in the final state.
/// Marks a view whose drawing advances its own render state (the session dial): it is drawn only by its own display
/// cycle, so departures never capture it or a container of it.
public protocol MotionUncapturable: NSView {}

public enum Motion {
    public static var policy = MotionPolicy()
    public static let revealKey = "motion-reveal"
    public static let moveKey = "motion-move"
    public static let fadeKey = "motion-fade"
    /// Stagger between successive items, one token per family so timings stay coherent.
    public enum Stagger {
        /// Departing rows (Start/Finish), as in the approved prototype.
        public static let leaving = 0.018
        /// Dial digits rolling within one value change.
        public static let digits = 0.028
        /// History bars growing from the baseline.
        public static let bars = 0.035
        /// Arriving rows (Start/Finish).
        public static let rows = 0.06
    }
    static let blurName = "motionBlur"
    /// Name of the blur filter this module adds, so a caller can read or animate its drawn radius.
    public static var blurFilterName: String { blurName }

    public static var reduced: Bool { policy.reduceMotion() }

    /// Views and layers with presentation in flight, so hiding a screen or turning on Reduce Motion
    /// can settle them at their (already final) model state.
    static let animatedViews = NSHashTable<NSView>.weakObjects()
    static let keyedLayers = NSMapTable<CALayer, NSString>.weakToStrongObjects()
    static let clocks = NSHashTable<MotionClock>.weakObjects()
    /// Views whose Core Image compositing this module turned on, so only those are turned back off.
    static let coreImageOwners = NSHashTable<NSView>.weakObjects()
    static let moves = NSMapTable<CALayer, MoveState>.weakToStrongObjects()
    static let stretches = NSMapTable<CALayer, StretchState>.weakToStrongObjects()
    /// The departing image each view left, while it may still be drawn, so the view coming back takes over from it.
    static let departures = NSMapTable<NSView, MotionGhost>.weakToWeakObjects()
    static var observers: [NSObjectProtocol] = []
    static func track(_ view: NSView) {
        animatedViews.add(view)
        observe()
    }
    /// Registers a presentation animation a caller keeps under its own key, so `settle` ends it too.
    public static func track(_ layer: CALayer, key: String) {
        keyedLayers.setObject(key as NSString, forKey: layer)
        observe()
    }
    /// Turning on Reduce Motion settles everything; a window that stops being visible (ordered out, minimised,
    /// fully occluded) settles what it contains, so reopening it never shows a stale transition.
    static func observe() {
        guard observers.isEmpty else { return }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            if Motion.reduced { Motion.settle() }
        })
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let window = note.object as? NSWindow, let content = window.contentView else { return }
                if window.isMiniaturized || !window.isVisible || !window.occlusionState.contains(.visible) { Motion.settle(content) }
            })
        }
    }
    /// Removes only the blur this module added; other content filters stay.
    public static func removeBlur(_ view: NSView) {
        guard !view.contentFilters.isEmpty else { return }
        view.contentFilters = view.contentFilters.filter { $0.name != blurName }
        // No filter left: composite the layer without the Core Image path again, unless someone else enabled it.
        if view.contentFilters.isEmpty, coreImageOwners.contains(view) { view.layerUsesCoreImageFilters = false; coreImageOwners.remove(view) }
    }
    /// Ends every motion inside `root` (or everywhere): animations, blur filters and departing images.
    public static func settle(_ root: NSView? = nil) {
        func inside(_ view: NSView) -> Bool { root.map { view === $0 || view.isDescendant(of: $0) } ?? true }
        for view in animatedViews.allObjects where inside(view) {
            view.layer?.removeAnimation(forKey: revealKey); view.layer?.removeAnimation(forKey: moveKey)
            view.layer?.removeAnimation(forKey: fadeKey)
            removeBlur(view)
            if view is MotionGhost { view.removeFromSuperview() }
        }
        for layer in keyedLayers.keyEnumerator().allObjects as? [CALayer] ?? [] {
            guard let key = keyedLayers.object(forKey: layer) as String? else { continue }
            guard root == nil || (layer.delegate as? NSView).map(inside) == true else { continue }
            layer.removeAnimation(forKey: key)
        }
        // CPU-drawn motion (digits, bars) jumps to its final frame and runs its completion.
        // A clock whose view is gone belongs to no screen in particular: only an unscoped settle finishes it.
        for clock in clocks.allObjects where clock.running && (clock.view.map(inside) ?? (root == nil)) { clock.finish() }
    }
    public static func canAnimate(_ view: NSView) -> Bool { !policy.reduceMotion() && policy.visible(view) }

    /// Content that has just become visible enters with a fade, a short rise and optional scale, as macOS does.
    /// `blur` adds a live Core Image pass per view; the app does not use it (15 blurred controls cost 15.5 ms a frame
    /// against 0.8 ms without, in the swift-motion GPU measurement). Under Reduce Motion it keeps only a brief
    /// opacity change; invisible views are left untouched.
    public static func reveal(_ view: NSView, delay: Double = 0, blur: CGFloat = 0, rise: CGFloat = 4,
                              scale: CGFloat = 1, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5),
                              spring: MotionSpring = .snappy) {
        guard policy.visible(view) else { return }
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        let target = Float(view.alphaValue)
        // Coming back while its departing image is still drawn (a quick reversal): the view takes over from that
        // image as drawn (opacity, blur and offset) and fades back at once, instead of the image fading out while
        // the view enters again from transparent after its row delay.
        if let ghost = departures.object(forKey: view), ghost.superview != nil {
            departures.removeObject(forKey: view)
            let drawn = drawnState(of: ghost)
            // The image's offset is expressed in its container; the view's in its own superview, so a nested view
            // takes the same offset on screen, converted between the two.
            let offset = carriedOffset(drawn.transform, from: ghost.superview, to: view.superview)
            ghost.removeFromSuperview()
            if drawn.opacity > 0.01 {
                // The view comes back sharp: the image's soft copy is static, and a live blur on the view would
                // cost a Core Image pass per frame (see `reveal`'s `blur`).
                fade(view, to: target, duration: 0.2, delay: 0, continuation: true, from: (drawn.opacity, offset, 0))
                return
            }
        }
        // A second entrance while one is already drawn continues from what is on screen instead of restarting
        // from transparent; one still waiting for its delay shows nothing yet and is simply replaced.
        // (Core Animation stamps beginTime on commit, so an entrance added this same turn has not been drawn.)
        // A continuation already running or holding for its row (a third entrance) continues the same way.
        let entering = layer.animation(forKey: revealKey) != nil && !entrancePending(layer)
        // (A continuation is marked as such, so it is recognised even before it is drawn, in the same turn.)
        let continuing = (layer.animation(forKey: fadeKey)?.value(forKey: continuationKey) as? Bool) == true
        if entering || continuing, layer.presentation() != nil {
            // Its row still enters in turn: the continuation holds the drawn state until the requested delay.
            // (Under Reduce Motion `fade` changes the opacity at once.)
            fade(view, to: target, duration: 0.2, delay: delay, continuation: true)
            return
        }
        layer.removeAnimation(forKey: revealKey)
        // A fresh entrance owns the view: a fade still running would fight it and later clear its blur.
        (layer.animation(forKey: fadeKey)?.delegate as? FadeBlurCleanup)?.view = nil
        layer.removeAnimation(forKey: fadeKey)
        track(view)
        if policy.reduceMotion() {
            removeBlur(view)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0; fade.toValue = target; fade.duration = 0.12
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: revealKey)
            return
        }
        let progress = spring.samples()
        // A view's layer transform is expressed in its superlayer's orientation, which follows the superview.
        let flipped = view.superview?.isFlipped == true
        let down: CGFloat = flipped ? rise : -rise
        let pivot = CGPoint(x: view.bounds.width * anchor.x, y: view.bounds.height * (flipped ? anchor.y : 1 - anchor.y))
        func transform(_ p: CGFloat) -> CATransform3D {
            let s = scale + (1 - scale) * p
            var t = CATransform3DMakeTranslation(pivot.x, pivot.y + down * (1 - p), 0)
            t = CATransform3DScale(t, s, s, 1)
            return CATransform3DTranslate(t, -pivot.x, -pivot.y, 0)
        }
        var parts: [CAAnimation] = [keyframes("opacity", progress.map { NSNumber(value: Float(min(1, $0 * 1.6)) * target) })]
        // A view already sliding keeps its slide: the two share the layer transform, and the later one would replace
        // the other outright, so the entrance only fades (and unblurs) in place while the slide carries it.
        if layer.animation(forKey: moveKey) == nil {
            parts.append(keyframes("transform", progress.map { NSValue(caTransform3D: transform(CGFloat($0))) }))
        }
        if blur > 0, installBlur(view) {
            parts.append(keyframes("filters.\(blurName).inputRadius", progress.map { NSNumber(value: Double(blur) * (1 - min(1, $0 * 2))) }))
        } else {
            // An unblurred entrance replacing a blurred one not drawn yet must not keep its filter at radius 0.
            removeBlur(view)
        }
        let group = CAAnimationGroup()
        group.animations = parts
        group.duration = spring.settlingDuration
        group.beginTime = delay > 0 ? layer.convertTime(CACurrentMediaTime(), from: nil) + delay : 0
        group.fillMode = .backwards
        group.delegate = FilterCleanup(view: view)
        let token = UUID().uuidString
        group.setValue(token, forKey: tokenKey)
        layer.add(group, forKey: revealKey)
        // The radius reaches 0 at half the progress, while the control is still faint and moving, so staggered
        // rows overlap few live blurs; the filter is dropped there instead of at the end of the spring tail.
        guard blur > 0, let clear = progress.firstIndex(where: { $0 >= 0.5 }) else { return }
        let offset = spring.settlingDuration * Double(clear) / Double(progress.count - 1)
        clearBlur(view, token: token, offset: offset, wait: delay + offset)
    }

    /// Puts this module's blur filter (radius 0 until animated) on `view`, replacing a previous one; false without Core Image.
    @discardableResult static func installBlur(_ view: NSView) -> Bool {
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return false }
        filter.name = blurName
        filter.setValue(0, forKey: kCIInputRadiusKey)
        if !view.layerUsesCoreImageFilters { coreImageOwners.add(view) }
        view.layerUsesCoreImageFilters = true
        view.contentFilters = view.contentFilters.filter { $0.name != blurName } + [filter]
        return true
    }

    /// Drops an entrance's blur once its radius is 0, timed from the entrance's committed start: Core Animation
    /// stamps that on commit, which a busy main thread can delay past the moment the entrance was added.
    static func clearBlur(_ view: NSView, token: String, offset: Double, wait: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, wait)) { [weak view] in
            guard let view, let layer = view.layer, let entrance = layer.animation(forKey: revealKey),
                  entrance.value(forKey: tokenKey) as? String == token else { return }
            if entrance.beginTime > 0 {
                let remaining = entrance.beginTime + offset - layer.convertTime(CACurrentMediaTime(), from: nil)
                if remaining > 0.002 { clearBlur(view, token: token, offset: offset, wait: remaining); return }
            }
            removeBlur(view)
        }
    }
    static let tokenKey = "motionToken"
    /// Not drawn yet: added this turn (Core Animation stamps `beginTime` on commit) or still waiting for its delay.
    static func notDrawnYet(_ animation: CAAnimation, on layer: CALayer) -> Bool {
        animation.beginTime == 0 || animation.beginTime > layer.convertTime(CACurrentMediaTime(), from: nil)
    }
    /// The layer has an entrance that has shown nothing yet.
    static func entrancePending(_ layer: CALayer) -> Bool {
        layer.animation(forKey: revealKey).map { notDrawnYet($0, on: layer) } ?? false
    }
    /// A drawn offset expressed in one view, as the same offset on screen in another (the translation only).
    static func carriedOffset(_ transform: CATransform3D, from source: NSView?, to target: NSView?) -> CATransform3D {
        guard let source, let target else { return CATransform3DIdentity }
        if source === target { return transform }
        guard source.window != nil, source.window === target.window else { return CATransform3DIdentity }
        let origin = target.convert(NSPoint.zero, from: source)
        let moved = target.convert(NSPoint(x: transform.m41, y: transform.m42), from: source)
        return CATransform3DMakeTranslation(moved.x - origin.x, moved.y - origin.y, 0)
    }
    /// How far a running animation has been drawn: Core Animation starts it when the transaction commits (it
    /// has not been drawn at all in the turn that added it), and a delayed one has not started yet.
    static func drawnElapsed(_ layer: CALayer, key: String) -> Double? {
        guard let animation = layer.animation(forKey: key) else { return nil }
        guard animation.beginTime > 0 else { return 0 }
        return max(0, layer.convertTime(CACurrentMediaTime(), from: nil) - animation.beginTime)
    }

    /// Slides a view from its previous frame to the frame it already has, starting from where it is drawn now.
    public static func move(_ view: NSView, from previous: NSRect, delay requestedDelay: Double = 0, spring: MotionSpring = .smooth) {
        guard canAnimate(view) else {
            if let layer = view.layer { layer.removeAnimation(forKey: moveKey); moves.removeObject(forKey: layer) }
            return
        }
        // Already where it was: a slide still running towards this frame finishes on its own spring.
        guard previous != view.frame else { return }
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        // A view whose entrance is not drawn yet (added this same turn, or still waiting for its row) was never seen
        // at its previous frame: no slide from there; its entrance rises in place at the new frame, as its row does.
        if layer.animation(forKey: moveKey) == nil, entrancePending(layer) { return }
        // Where the running slide draws the view now, computed from its own spring: exact even when the
        // previous slide was added in this same turn and the presentation layer has not caught up yet.
        let elapsed = drawnElapsed(layer, key: moveKey)
        let running = elapsed == nil ? nil : moves.object(forKey: layer)
        var current = running.map { $0.offset(after: elapsed ?? 0) } ?? .zero
        // A slide redirected mid-flight turns at once with its drawn speed (a quick Start → Finish reversal);
        // only a view at rest waits for the requested delay.
        let delay = running == nil ? requestedDelay : 0
        let velocity = running.map { $0.velocity(after: elapsed ?? 0) } ?? .zero
        // A view still rising in its entrance: the slide takes over the drawn rise instead of snapping it away.
        // (The drawn translation only: an entrance that also scales is never slid; the sound panel, the one that
        // scales, does not move.)
        if layer.animation(forKey: moveKey) == nil, let entrance = layer.animation(forKey: revealKey) as? CAAnimationGroup,
           let drawn = layer.presentation() {
            current = CGPoint(x: drawn.transform.m41, y: drawn.transform.m42)
            // The slide now owns the transform: the entrance keeps its fade and blur on its own timeline (same start,
            // same token) without its rise, which would otherwise reappear if it outlasted the slide.
            if let parts = entrance.animations, parts.contains(where: { ($0 as? CAPropertyAnimation)?.keyPath == "transform" }),
               let rest = entrance.copy() as? CAAnimationGroup {
                rest.animations = parts.filter { ($0 as? CAPropertyAnimation)?.keyPath != "transform" }
                layer.add(rest, forKey: revealKey)
            }
        }
        // Centre to centre, so a view that also changes size does not slide sideways.
        let start = CGPoint(x: previous.midX - view.frame.midX + current.x, y: previous.midY - view.frame.midY + current.y)
        // A view that also changes size (the dial in a full-screen window) scales from its drawn size on the
        // same spring instead of jumping to the new one; the drawn size includes a running slide's own scale.
        let drawnScale = running.map { $0.scale(after: elapsed ?? 0) } ?? CGPoint(x: 1, y: 1)
        let size = view.frame.size
        let scaleStart = CGPoint(x: size.width > 0 ? previous.width * drawnScale.x / size.width - 1 : 0,
                                 y: size.height > 0 ? previous.height * drawnScale.y / size.height - 1 : 0)
        // The running scale speed is relative to the previous size: converted, the drawn growth speed carries over.
        let scaleVelocity = running.map { state -> CGPoint in
            let speed = state.scaleVelocity(after: elapsed ?? 0)
            return CGPoint(x: size.width > 0 ? speed.x * previous.width / size.width : 0,
                           y: size.height > 0 ? speed.y * previous.height / size.height : 0)
        } ?? .zero
        layer.removeAnimation(forKey: moveKey)
        let state = MoveState(start: start, velocity: velocity, scaleStart: scaleStart, scaleVelocity: scaleVelocity, spring: spring)
        moves.setObject(state, forKey: layer)
        track(view)
        let count = 36
        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let animation = keyframes("transform", (0...count).map {
            guard $0 < count else { return NSValue(caTransform3D: CATransform3DIdentity) }
            let after = spring.settlingDuration * Double($0) / Double(count)
            let offset = state.offset(after: after), scale = state.scale(after: after)
            // Scaled about the view's centre: a layer-backed view's anchor is its origin.
            var transform = CATransform3DMakeTranslation(offset.x + centre.x, offset.y + centre.y, 0)
            transform = CATransform3DScale(transform, scale.x, scale.y, 1)
            return NSValue(caTransform3D: CATransform3DTranslate(transform, -centre.x, -centre.y, 0))
        })
        animation.duration = spring.settlingDuration
        animation.beginTime = delay > 0 ? layer.convertTime(CACurrentMediaTime(), from: nil) + delay : 0
        animation.fillMode = .backwards
        layer.add(animation, forKey: moveKey)
    }

    /// Selection indicator whose leading edge travels on a quicker spring than its trailing edge,
    /// so it stretches towards the target and settles back to the target width. Horizontal only: the vertical
    /// position and height are the target's from the first frame (selection rows never move vertically).
    public static func stretch(_ layer: CALayer, from previous: CGRect, to target: CGRect, key: String,
                               velocity: (left: CGFloat, right: CGFloat) = (0, 0)) {
        let state = StretchState(from: previous, to: target, velocity: velocity)
        stretches.setObject(state, forKey: layer)
        let edges = state.track()
        // Layer-backed views anchor at their origin, so position.x is the leading-left edge.
        let position = keyframes("position.x", edges.map { NSNumber(value: Double($0.minX + layer.anchorPoint.x * $0.width)) })
        let width = keyframes("bounds.size.width", edges.map { NSNumber(value: Double($0.width)) })
        let group = CAAnimationGroup()
        group.animations = [position, width]
        group.duration = StretchState.duration
        layer.add(group, forKey: key)
        track(layer, key: key)
    }
    /// Moves a capsule-shaped selection indicator to `target`: the model frame is final at once and, when
    /// `animated`, the drawn edges stretch from where they are now, keeping the rounded ends undistorted.
    public static func stretchIndicator(_ view: NSView, to target: NSRect, animated: Bool, key: String = "selection") {
        view.wantsLayer = true
        guard view.frame != target else { return }
        // Where the running stretch draws the edges now, and how fast they move, from its own springs: exact
        // even in the same turn, and a quick reversal keeps the drawn speed instead of stopping dead.
        let elapsed = view.layer.flatMap { drawnElapsed($0, key: key) } ?? 0
        let running = view.layer.flatMap { layer in layer.animation(forKey: key) != nil ? stretches.object(forKey: layer) : nil }
        let velocity = running.map { $0.velocity(after: elapsed) } ?? (0, 0)
        let start = running.map { $0.edges(after: elapsed) }.map { NSRect(x: $0.left, y: target.minY, width: max(1, $0.right - $0.left), height: target.height) }
            ?? view.layer?.presentation().map { drawn in
            NSRect(x: drawn.position.x - drawn.anchorPoint.x * drawn.bounds.width, y: target.minY,
                   width: drawn.bounds.width, height: target.height)
        } ?? view.frame
        let animate = animated && view.frame.width > 0
        view.layer?.removeAnimation(forKey: key)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        view.frame = target
        CATransaction.commit()
        guard animate, let layer = view.layer else { return }
        keepCapsuleEnds(layer, size: target.size)
        stretch(layer, from: start, to: target, key: key, velocity: velocity)
    }
    /// The width animates while the drawn contents stay fixed: stretch only the straight middle of the capsule.
    public static func keepCapsuleEnds(_ layer: CALayer, size: NSSize) {
        guard size.width > size.height else { layer.contentsCenter = CGRect(x: 0, y: 0, width: 1, height: 1); return }
        let cap = size.height / 2 / size.width
        layer.contentsCenter = CGRect(x: cap, y: 0, width: max(0.001, 1 - 2 * cap), height: 1)
    }
    /// Sampled frames of `stretch`, exposed for verification.
    public static func edgeTrack(from previous: CGRect, to target: CGRect, count: Int = 36,
                                 velocity: (left: CGFloat, right: CGFloat) = (0, 0)) -> [CGRect] {
        StretchState(from: previous, to: target, velocity: velocity).track(count: count)
    }

    /// Leaves a blurred, fading image of views that are about to disappear; the caller hides the views themselves in the same turn.
    public static func dissolve(_ views: [NSView], in container: NSView, duration: Double = 0.11) {
        dissolve(rows: [views], in: container, duration: duration)
    }
    /// Rows leave in order, `stagger` apart; each image holds its drawn opacity until its row's turn and keeps
    /// the stacking order of the view it replaces, so a selection capsule never covers its departing label.
    public static func dissolve(rows: [[NSView]], in container: NSView, duration: Double = 0.11, stagger: Double = 0) {
        guard canAnimate(container) else { return }
        container.wantsLayer = true
        for (order, views) in rows.enumerated() {
            dissolveRow(views, in: container, duration: duration, delay: stagger * Double(order))
        }
    }
    /// False for a view that is, or contains, one whose drawing advances its own state (`MotionUncapturable`):
    /// capturing it for a departure would draw it outside its display cycle.
    static func capturable(_ view: NSView) -> Bool {
        !(view is MotionUncapturable) && view.subviews.allSatisfy(capturable)
    }
    static func dissolveRow(_ views: [NSView], in container: NSView, duration: Double, delay: Double) {
        for view in views where !view.isHiddenOrHasHiddenAncestor && view.superview != nil && view.bounds.width > 0 && view.bounds.height > 0 {
            guard capturable(view) else { assertionFailure("Motion.dissolve cannot capture \(type(of: view))"); continue }
            // Start from what is drawn: a control still entering leaves from its partial opacity and offset,
            // and one inside a fading or transparent container leaves no brighter than it was seen.
            let drawn = view.layer?.presentation()
            var opacity = drawn?.opacity ?? Float(view.alphaValue)
            // An entrance not drawn yet (added this turn, or still waiting for its delay) has shown nothing.
            if let layer = view.layer, entrancePending(layer) { opacity = 0 }
            // A control still entering is drawn blurred: the ghost keeps that blur instead of snapping sharp.
            let drawnBlur = max(0, (drawn?.value(forKeyPath: "filters.\(blurName).inputRadius") as? NSNumber)?.doubleValue ?? 0)
            var ancestor = view.superview
            while let current = ancestor, current !== container {
                opacity *= current.layer?.presentation()?.opacity ?? Float(current.alphaValue)
                ancestor = current.superview
            }
            // Only the part the user can see: content clipped by a scroll view must not spill over its edges.
            var visible = view.bounds
            if let clip = view.enclosingScrollView?.contentView { visible = visible.intersection(view.convert(clip.bounds, from: clip)) }
            guard opacity > 0.01, !visible.isEmpty, let rep = view.bitmapImageRepForCachingDisplay(in: visible) else { continue }
            view.cacheDisplay(in: visible, to: rep)
            var frame = container.convert(visible, from: view)
            var stretched = false
            // A shape still stretching (a selection capsule) leaves from its drawn position and width, not the model's.
            if let drawn, let layer = view.layer, let parent = view.superview, visible == view.bounds,
               drawn.position != layer.position || drawn.bounds.size != layer.bounds.size {
                stretched = drawn.bounds.size != layer.bounds.size
                let drawnFrame = CGRect(x: drawn.position.x - layer.anchorPoint.x * drawn.bounds.width,
                                        y: drawn.position.y - layer.anchorPoint.y * drawn.bounds.height,
                                        width: drawn.bounds.width, height: drawn.bounds.height)
                frame = container.convert(drawnFrame, from: parent)
            }
            guard let sharpImage = rep.cgImage else { continue }
            let ghost = MotionGhost(frame: frame)
            ghost.wantsLayer = true; ghost.layerContentsRedrawPolicy = .never
            // The image is static, so its blur is computed once here and the dissolve is a cross-fade of two
            // plain layers: no live Core Image pass per leaving control while the arriving rows are blurring.
            // The soft copy bleeds past the control's edges (twice the radius), as a blur does, instead of keeping a
            // hard silhouette; a stretched capsule keeps its own bounds so its rounded ends stay mapped.
            let pixelScale = CGFloat(sharpImage.width) / max(1, visible.width)
            let bleed = stretched ? 0 : Int((dissolveBlur * 2 * pixelScale).rounded(.up))
            let blurredImage = blurredCopy(sharpImage, radius: dissolveBlur * pixelScale, bleed: bleed)
            let bleedPoints = blurredImage == nil ? 0 : CGFloat(bleed) / pixelScale
            let sharp = CALayer(), blurred = CALayer()
            for (part, image) in [(blurred, blurredImage ?? sharpImage), (sharp, sharpImage)] {
                part.contents = image; part.contentsGravity = .resize
                let outset = part === blurred ? bleedPoints : 0
                part.frame = ghost.bounds.insetBy(dx: -outset, dy: -outset); part.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
                // Stretched to its drawn width, a capsule's image keeps its rounded ends instead of turning oval.
                if stretched { keepCapsuleEnds(part, size: visible.size) }
                ghost.layer?.addSublayer(part)
            }
            ghost.identifier = NSUserInterfaceItemIdentifier("motion-ghost")
            ghost.setAccessibilityElement(false)
            // Stacked just above the view, or above its ancestor that is the container's child (a control in a
            // scrolled body), so it never covers a sibling of that ancestor drawn above it (the dial).
            var holder: NSView = view
            while let parent = holder.superview, parent !== container { holder = parent }
            if holder.superview === container { container.addSubview(ghost, positioned: .above, relativeTo: holder) }
            else { container.addSubview(ghost) }
            track(ghost)
            departures.setObject(ghost, forKey: view)
            guard let layer = ghost.layer else { ghost.removeFromSuperview(); continue }
            CATransaction.begin()
            CATransaction.setCompletionBlock { ghost.removeFromSuperview() }
            layer.opacity = 0
            if let drawn, let parent = view.superview {
                if parent === container { layer.transform = drawn.transform }
                else if drawn.transform.m41 != 0 || drawn.transform.m42 != 0 {
                    // Nested deeper (a control in a scrolled body): the drawn offset, expressed in the container.
                    let origin = container.convert(NSPoint.zero, from: parent)
                    let moved = container.convert(NSPoint(x: drawn.transform.m41, y: drawn.transform.m42), from: parent)
                    layer.transform = CATransform3DMakeTranslation(moved.x - origin.x, moved.y - origin.y, 0)
                }
            }
            // A control still entering is drawn partly blurred: the cross-fade starts that far along.
            let blurredShare = Float(min(drawnBlur, Double(dissolveBlur)) / Double(dissolveBlur))
            sharp.opacity = 0; blurred.opacity = 1
            let begin = delay > 0 ? layer.convertTime(CACurrentMediaTime(), from: nil) + delay : 0
            func animate(_ target: CALayer, _ from: Float, _ to: Float, _ key: String) {
                let change = CABasicAnimation(keyPath: "opacity"); change.fromValue = from; change.toValue = to
                change.duration = duration; change.beginTime = begin
                if delay > 0 { change.fillMode = .backwards }
                change.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                target.add(change, forKey: key)
            }
            animate(layer, opacity, 0, "motion-dissolve")
            animate(sharp, 1 - blurredShare, 0, "motion-dissolve-sharp")
            animate(blurred, blurredShare, 1, "motion-dissolve-blur")
            CATransaction.commit()
        }
    }

    /// What a departing image shows now: its starting state until its fade is drawn (added this turn or waiting for
    /// its row), then the drawn one. The blur is the share of the soft copy in the cross-fade, as a radius.
    static func drawnState(of ghost: MotionGhost) -> (opacity: Float, transform: CATransform3D, blur: Double) {
        guard let layer = ghost.layer, let fade = layer.animation(forKey: "motion-dissolve") as? CABasicAnimation,
              let from = (fade.fromValue as? NSNumber)?.floatValue else { return (0, CATransform3DIdentity, 0) }
        let soft = layer.sublayers?.first { $0.animation(forKey: "motion-dissolve-blur") != nil }
        let softFrom = ((soft?.animation(forKey: "motion-dissolve-blur") as? CABasicAnimation)?.fromValue as? NSNumber)?.floatValue ?? 0
        if notDrawnYet(fade, on: layer) {
            return (from, layer.transform, Double(softFrom) * Double(dissolveBlur))
        }
        let drawn = layer.presentation()
        let share = soft?.presentation()?.opacity ?? softFrom
        return (drawn?.opacity ?? from, drawn?.transform ?? layer.transform, Double(share) * Double(dissolveBlur))
    }

    /// Radius, in points, that a leaving control's image reaches as it dissolves.
    public static let dissolveBlur: CGFloat = 5
    /// A soft copy of `image` for a dissolve: scaled down and back up with high-quality interpolation, which
    /// approximates a Gaussian blur of about `radius` pixels in Core Graphics alone (no per-frame filter).
    /// `bleed` transparent pixels on every side let the blur spread past the image's edges; the copy grows by them.
    public static func blurredCopy(_ image: CGImage, radius: CGFloat, bleed: Int = 0) -> CGImage? {
        let factor = max(1, radius / 1.5)
        let bleed = max(0, bleed)
        let width = image.width + bleed * 2, height = image.height + bleed * 2
        let small = (max(1, Int((CGFloat(width) / factor).rounded())), max(1, Int((CGFloat(height) / factor).rounded())))
        // The copy keeps the sharp image's RGB space, so cross-fading the two never shifts colour.
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        // Transparent margins keep the soft edge inside the image instead of clamping it to a hard border.
        let margin = 2
        guard let down = CGContext(data: nil, width: small.0 + margin * 2, height: small.1 + margin * 2, bitsPerComponent: 8,
                                   bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
        down.interpolationQuality = .high
        let shrinkX = CGFloat(small.0) / CGFloat(width), shrinkY = CGFloat(small.1) / CGFloat(height)
        down.draw(image, in: CGRect(x: CGFloat(margin) + CGFloat(bleed) * shrinkX, y: CGFloat(margin) + CGFloat(bleed) * shrinkY,
                                    width: CGFloat(image.width) * shrinkX, height: CGFloat(image.height) * shrinkY))
        guard let reduced = down.makeImage(),
              let up = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: info) else { return nil }
        up.interpolationQuality = .high
        let scaleX = CGFloat(width) / CGFloat(small.0), scaleY = CGFloat(height) / CGFloat(small.1)
        up.draw(reduced, in: CGRect(x: -CGFloat(margin) * scaleX, y: -CGFloat(margin) * scaleY,
                                    width: CGFloat(small.0 + margin * 2) * scaleX, height: CGFloat(small.1 + margin * 2) * scaleY))
        return up.makeImage()
    }

    /// Fades `view` to `opacity`, continuing from what is drawn. An entrance still in flight hands over its drawn
    /// opacity, offset and blur: fading in glides the offset home, fading out holds it, and the blur clears with
    /// the fade. Model opacity is final at once; Reduce Motion and invisible views change without animation.
    public static func fade(_ view: NSView, to opacity: Float, duration: Double, delay: Double = 0) {
        fade(view, to: opacity, duration: duration, delay: delay, continuation: false)
    }
    /// Marks a fade that continues an entrance, so a later entrance continues it too, even in the same turn.
    static let continuationKey = "motion-continuation"
    /// `from`: what is drawn elsewhere (the departing image a returning view takes over), used instead of the layer's.
    static func fade(_ view: NSView, to opacity: Float, duration: Double, delay: Double, continuation: Bool,
                     from start: (opacity: Float, transform: CATransform3D, blur: Double)? = nil) {
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        // An entrance not drawn yet (added this turn, or waiting for its delay) has shown nothing: start from unseen.
        let pending = entrancePending(layer)
        let drawn = pending ? nil : layer.presentation()
        let from = start?.opacity ?? (pending ? 0 : drawn?.opacity ?? (opacity == 1 ? 0 : 1))
        let transform = start?.transform ?? drawn?.transform ?? CATransform3DIdentity
        let blur = start?.blur ?? (drawn?.value(forKeyPath: "filters.\(blurName).inputRadius") as? NSNumber)?.doubleValue ?? 0
        // This fade now owns the blur: the entrance being replaced must not clear it when it stops.
        (layer.animation(forKey: revealKey)?.delegate as? FilterCleanup)?.view = nil
        layer.removeAnimation(forKey: fadeKey); layer.removeAnimation(forKey: revealKey)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        view.alphaValue = CGFloat(opacity)
        CATransaction.commit()
        guard canAnimate(view) else { removeBlur(view); return }
        let change = CABasicAnimation(keyPath: "opacity")
        change.fromValue = from; change.toValue = opacity
        var parts: [CAAnimation] = [change]
        // A running slide owns the transform (as in `reveal`): the fade leaves it to the slide.
        if !CATransform3DIsIdentity(transform), layer.animation(forKey: moveKey) == nil {
            let shape = CABasicAnimation(keyPath: "transform")
            shape.fromValue = NSValue(caTransform3D: transform)
            // Fading out to nothing holds the offset (the view is gone when it would snap home); any other fade glides
            // it home, so a fade to a partial opacity never jumps at its end.
            shape.toValue = opacity == 0 ? shape.fromValue : NSValue(caTransform3D: CATransform3DIdentity)
            parts.append(shape)
        }
        let group = CAAnimationGroup()
        if blur > 0.01 {
            let clear = CABasicAnimation(keyPath: "filters.\(blurName).inputRadius")
            clear.fromValue = blur; clear.toValue = 0
            parts.append(clear)
            group.delegate = FadeBlurCleanup(view: view)
        } else { removeBlur(view) }
        group.animations = parts; group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        if delay > 0 {
            group.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            group.fillMode = .backwards
        }
        if continuation { group.setValue(true, forKey: continuationKey) }
        layer.add(group, forKey: fadeKey)
        track(view)
    }

    static func keyframes(_ keyPath: String, _ values: [Any]) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.calculationMode = .linear
        return animation
    }
}

/// Offset of a running slide, from its start offset, starting velocity and spring.
final class MoveState {
    let start: CGPoint, velocity: CGPoint, spring: MotionSpring
    /// Scale minus one on each axis at the start, and its speed; zero for a view that keeps its size.
    let scaleStart: CGPoint, scaleSpeed: CGPoint
    init(start: CGPoint, velocity: CGPoint = .zero, scaleStart: CGPoint = .zero, scaleVelocity: CGPoint = .zero, spring: MotionSpring) {
        self.start = start; self.velocity = velocity; self.spring = spring
        self.scaleStart = scaleStart; self.scaleSpeed = scaleVelocity
    }
    func scale(after elapsed: Double) -> CGPoint {
        guard elapsed < spring.settlingDuration else { return CGPoint(x: 1, y: 1) }
        return CGPoint(x: 1 + spring.displacement(at: elapsed, from: Double(scaleStart.x), velocity: Double(scaleSpeed.x)),
                       y: 1 + spring.displacement(at: elapsed, from: Double(scaleStart.y), velocity: Double(scaleSpeed.y)))
    }
    func scaleVelocity(after elapsed: Double) -> CGPoint {
        guard elapsed > 0 else { return scaleSpeed }
        guard elapsed < spring.settlingDuration else { return .zero }
        return CGPoint(x: spring.speed(at: elapsed, from: Double(scaleStart.x), velocity: Double(scaleSpeed.x)),
                       y: spring.speed(at: elapsed, from: Double(scaleStart.y), velocity: Double(scaleSpeed.y)))
    }
    func offset(after elapsed: Double) -> CGPoint {
        guard elapsed < spring.settlingDuration else { return .zero }
        return CGPoint(x: spring.displacement(at: elapsed, from: Double(start.x), velocity: Double(velocity.x)),
                       y: spring.displacement(at: elapsed, from: Double(start.y), velocity: Double(velocity.y)))
    }
    func velocity(after elapsed: Double) -> CGPoint {
        guard elapsed > 0 else { return velocity }
        guard elapsed < spring.settlingDuration else { return .zero }
        return CGPoint(x: spring.speed(at: elapsed, from: Double(start.x), velocity: Double(velocity.x)),
                       y: spring.speed(at: elapsed, from: Double(start.y), velocity: Double(velocity.y)))
    }
}

/// Edges of a running selection stretch: the edge in the direction of travel leads on the quicker spring,
/// the other trails; each starts from its drawn place and speed and comes to rest on the target.
final class StretchState {
    let target: CGRect
    let left: (start: CGFloat, velocity: CGFloat, spring: MotionSpring)
    let right: (start: CGFloat, velocity: CGFloat, spring: MotionSpring)
    static var duration: Double { MotionSpring.trailing.settlingDuration }
    init(from previous: CGRect, to target: CGRect, velocity: (left: CGFloat, right: CGFloat)) {
        let forward = target.midX >= previous.midX
        self.target = target
        left = (previous.minX - target.minX, velocity.left, forward ? .trailing : .leading)
        right = (previous.maxX - target.maxX, velocity.right, forward ? .leading : .trailing)
    }
    func edges(after elapsed: Double) -> (left: CGFloat, right: CGFloat) {
        guard elapsed < Self.duration else { return (target.minX, target.maxX) }
        func place(_ edge: (start: CGFloat, velocity: CGFloat, spring: MotionSpring)) -> CGFloat {
            CGFloat(edge.spring.displacement(at: elapsed, from: Double(edge.start), velocity: Double(edge.velocity)))
        }
        return (target.minX + place(left), target.maxX + place(right))
    }
    func velocity(after elapsed: Double) -> (left: CGFloat, right: CGFloat) {
        guard elapsed > 0 else { return (left.velocity, right.velocity) }
        guard elapsed < Self.duration else { return (0, 0) }
        func speed(_ edge: (start: CGFloat, velocity: CGFloat, spring: MotionSpring)) -> CGFloat {
            CGFloat(edge.spring.speed(at: elapsed, from: Double(edge.start), velocity: Double(edge.velocity)))
        }
        return (speed(left), speed(right))
    }
    func track(count: Int = 36) -> [CGRect] {
        (0...count).map { index in
            // The last sample is exactly the target.
            let edge: (left: CGFloat, right: CGFloat) = index == count ? (target.minX, target.maxX) : edges(after: Self.duration * Double(index) / Double(count))
            return CGRect(x: edge.left, y: target.minY, width: max(1, edge.right - edge.left), height: target.height)
        }
    }
}

/// A departing control's image: never hit-tested or announced, removed when its fade completes.
final class MotionGhost: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Removes the temporary blur filter so settled layers are composited without an offscreen pass.
final class FilterCleanup: NSObject, CAAnimationDelegate {
    /// Cleared by whoever takes over the entrance and its blur (for example a fade continuing from it).
    weak var view: NSView?
    init(view: NSView) { self.view = view }
    func animationDidStop(_ animation: CAAnimation, finished: Bool) {
        guard let view, view.layer?.animation(forKey: Motion.revealKey) == nil else { return }
        Motion.removeBlur(view)
    }
}

/// Removes the blur a handed-over fade was clearing once that fade completes; a newer fade or a settle owns it otherwise.
final class FadeBlurCleanup: NSObject, CAAnimationDelegate {
    weak var view: NSView?
    init(view: NSView) { self.view = view }
    func animationDidStop(_ animation: CAAnimation, finished: Bool) {
        guard let view else { return }
        // Removed without finishing: clear the blur too, unless a newer fade or entrance now owns it.
        if !finished, let layer = view.layer, layer.animation(forKey: Motion.fadeKey) != nil || layer.animation(forKey: Motion.revealKey) != nil { return }
        Motion.removeBlur(view)
    }
}

/// Frame clock for presentation drawn by the CPU (digits, chart bars). It runs in common run loop modes so
/// menus and live resize do not freeze it, and it stops as soon as its view can no longer animate.
/// On screen it follows the display, capped at 60 Hz because each frame is a CPU drawing or a full GPU render
/// with readback (the dial renders off the main thread and skips ticks while a frame is still in flight).
/// Off screen (headless checks) it falls back to a 60 Hz timer.
public final class MotionClock: NSObject {
    private var timer: Timer?
    private var link: CADisplayLink?
    public private(set) weak var view: NSView?
    private var frame: ((Double) -> Bool)?
    private var stop: (() -> Void)?
    public private(set) var began = 0.0
    public var running: Bool { timer != nil || link != nil }
    public override init() { super.init() }
    deinit { timer?.invalidate(); link?.invalidate() }
    /// `frame` receives the elapsed time and returns false when finished; `stop` then runs once (also when the
    /// clock is settled). `cancel()`, and starting again, drop it unrun: the caller has already settled its state.
    public func start(for view: NSView, frame: @escaping (Double) -> Bool, stop: @escaping () -> Void) {
        cancel()
        began = ProcessInfo.processInfo.systemUptime
        self.view = view; self.frame = frame; self.stop = stop
        Motion.clocks.add(self); Motion.observe()
        if view.window?.isVisible == true {
            // The link retains its target; a weak proxy lets a clock whose view left mid-motion be released.
            let link = view.displayLink(target: MotionClockTarget(self), selector: #selector(MotionClockTarget.tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                self.tick()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }
    fileprivate func tick() {
        guard let view, Motion.canAnimate(view), frame?(now) == true else {
            let stop = self.stop
            cancel(); stop?()
            return
        }
    }
    /// Ends now as if the motion had completed: `stop` runs and draws the final state.
    public func finish() {
        let stop = self.stop
        cancel(); stop?()
    }
    public func cancel() {
        timer?.invalidate(); timer = nil; link?.invalidate(); link = nil
        frame = nil; stop = nil
    }
    public var now: Double { ProcessInfo.processInfo.systemUptime - began }
}

private final class MotionClockTarget: NSObject {
    weak var clock: MotionClock?
    init(_ clock: MotionClock) { self.clock = clock }
    @objc func tick(_ link: CADisplayLink) {
        guard let clock else { link.invalidate(); return }
        clock.tick()
    }
}
