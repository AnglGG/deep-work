import AppKit
import QuartzCore

/// A view that is clickable in its own regions (a row, a menu, the calendar grid) and owns no control there: it says
/// which cursor goes where, in its own coordinates; nil leaves the question to the view behind it.
public protocol PointerCursor: NSView {
    func pointerCursor(at point: NSPoint) -> NSCursor?
}

/// The cursor under the pointer: the pointing hand over what can be clicked, the I-beam where one writes.
public enum Pointer {
    /// What the views under `point` (window coordinates) want: the nearest `PointerCursor` that answers, else the arrow.
    public static func cursor(in window: NSWindow, at point: NSPoint) -> NSCursor {
        guard let content = window.contentView else { return .arrow }
        var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        while let current = view {
            if Self.writable(current) { return .iBeam }
            // A control with its feedback answers for itself: its cursor, or the arrow while disabled.
            if let feedback = current.trackingAreas.lazy.compactMap({ $0.owner as? ControlFeedback }).first {
                return (current as? NSControl)?.isEnabled == false ? .arrow : feedback.cursor ?? .arrow
            }
            if let owner = current as? PointerCursor, let cursor = owner.pointerCursor(at: owner.convert(point, from: nil)) { return cursor }
            view = current.superview
        }
        return .arrow
    }
    /// A field or text view one can type in (or select from) takes the I-beam.
    static func writable(_ view: NSView) -> Bool {
        if let field = view as? NSTextField { return field.isEditable && field.isEnabled }
        if let text = view as? NSTextView { return text.isEditable || text.isSelectable }
        return false
    }
    /// Sets the cursor for where `event` happened (a control the pointer just left hands it back to what is under it).
    public static func update(_ event: NSEvent) {
        guard let window = event.window else { return }
        cursor(in: window, at: event.locationInWindow).set()
    }
}

/// Hover and press feedback shared by every clickable control, so they all answer the pointer the same way:
/// a wash that eases in under the pointer (and out, slower, when it leaves), a deeper wash at once while pressed
/// and a small press scale. The control owns one, calls `press(_:)` around its click and draws `wash()` (or blends
/// with `amount`) over its shape. The tracking area belongs to this object, so the control overrides nothing for
/// hover. Reduce Motion and hidden windows keep the colour change and drop the easing and the scale.
public final class ControlFeedback: NSObject {
    /// What the wash is drawn over: a light surface (ink wash) or a `primary` ink fill (wash of its text colour).
    public enum Tone { case surface, primary }
    public static let pressKey = "motion-press"
    /// Seconds to ease the hover in and out, and the press scale down and back.
    public static let enter = 0.11, leave = 0.2, pressDown = 0.09, pressUp = 0.18

    /// The drawn hover amount, 0…1 (eased; 0 for a disabled control).
    public var amount: CGFloat { enabled ? eased : 0 }
    public private(set) var hovering = false
    public private(set) var pressed = false
    /// The cursor over the control: the pointing hand, as everything that can be clicked; nil keeps the arrow.
    public var cursor: NSCursor?
    /// Whether a press shrinks the control (about 3 pt in all, never below 0.96).
    public var scales: Bool
    private weak var view: NSView?
    private var eased: CGFloat = 0
    private let clock = MotionClock()
    private var enabled: Bool { (view as? NSControl)?.isEnabled ?? true }

    /// `tracks` false for a view that follows the pointer itself (a row with its own rules) and calls `hover(_:)`.
    public init(_ view: NSView, cursor: NSCursor? = .pointingHand, scales: Bool = true, tracks: Bool = true) {
        self.view = view; self.cursor = cursor; self.scales = scales
        super.init()
        if tracks { view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self)) }
    }

    // This owner is not an NSResponder: without explicit selectors Swift exports `mouseEnteredWithEvent:` and AppKit,
    // which sends `mouseEntered:`, never reached it (no hover and no hand in the installed app, 10/11/2026). The
    // cursor is also set on entering and kept on every move, in case the view under the pointer answers the arrow.
    @objc(mouseEntered:) public func mouseEntered(with event: NSEvent) { hover(true); showCursor() }
    @objc(mouseMoved:) public func mouseMoved(with event: NSEvent) { showCursor() }
    private func showCursor() { if enabled, let cursor, NSCursor.current !== cursor { cursor.set() } }
    @objc(mouseExited:) public func mouseExited(with event: NSEvent) {
        hover(false)
        if let cursor, NSCursor.current === cursor { Pointer.update(event) }
    }
    @objc(cursorUpdate:) public func cursorUpdate(with event: NSEvent) { if enabled { (cursor ?? .arrow).set() } }

    /// The pointer came over the control or left it.
    public func hover(_ inside: Bool) {
        guard inside != hovering, let view else { return }
        hovering = inside
        let from = eased, target: CGFloat = inside ? 1 : 0
        // Back where it is drawn before a frame ran (in and out at once): the easing that was starting must not finish.
        guard from != target else { clock.cancel(); return }
        guard Motion.canAnimate(view) else { clock.cancel(); eased = target; view.needsDisplay = true; return }
        let duration = (inside ? Self.enter : Self.leave) * Double(abs(target - from))
        clock.start(for: view, frame: { [weak self] elapsed in
            guard let self else { return false }
            let progress = min(1, elapsed / duration)
            self.eased = from + (target - from) * CGFloat(1 - pow(1 - progress, 3))
            self.view?.needsDisplay = true
            return progress < 1
        }, stop: { [weak self] in self?.eased = target; self?.view?.needsDisplay = true })
    }

    /// The control went down under the pointer or came back up. The fill changes at once; the scale eases.
    public func press(_ down: Bool) {
        guard down != pressed, let view else { return }
        pressed = down; view.needsDisplay = true
        guard scales else { return }
        guard Motion.canAnimate(view), enabled else { view.layer?.removeAnimation(forKey: Self.pressKey); return }
        view.wantsLayer = true
        guard let layer = view.layer, layer.animation(forKey: Motion.moveKey) == nil, layer.animation(forKey: Motion.revealKey) == nil else { return }
        let running = layer.animation(forKey: Self.pressKey) != nil
        let from = running ? layer.presentation()?.transform ?? CATransform3DIdentity : CATransform3DIdentity
        let change = CABasicAnimation(keyPath: "transform")
        change.fromValue = NSValue(caTransform3D: from)
        change.toValue = NSValue(caTransform3D: down ? Self.transform(Self.scale(for: view.bounds.size), in: layer) : CATransform3DIdentity)
        change.duration = down ? Self.pressDown : Self.pressUp
        change.timingFunction = CAMediaTimingFunction(name: .easeOut)
        if down { change.fillMode = .forwards; change.isRemovedOnCompletion = false }
        layer.add(change, forKey: Self.pressKey)
        Motion.track(layer, key: Self.pressKey)
    }

    /// The press scale of a control of `size`: about 3 pt narrower in all, so a wide row barely moves.
    public static func scale(for size: NSSize) -> CGFloat { max(0.96, 1 - 3 / max(1, size.width)) }
    /// `scale` about the layer's centre, whatever its anchor point.
    static func transform(_ scale: CGFloat, in layer: CALayer) -> CATransform3D {
        let pivot = CGPoint(x: layer.bounds.width * (0.5 - layer.anchorPoint.x), y: layer.bounds.height * (0.5 - layer.anchorPoint.y))
        var transform = CATransform3DMakeTranslation(pivot.x, pivot.y, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        return CATransform3DTranslate(transform, -pivot.x, -pivot.y, 0)
    }

    /// Opacity of the wash right now: hover eases up to the first value, a press adds the rest at once.
    public func strength(_ tone: Tone = .surface) -> CGFloat {
        guard enabled else { return 0 }
        let (over, down): (CGFloat, CGFloat) = tone == .surface ? (0.055, 0.05) : (0.14, 0.1)
        return over * max(eased, pressed ? 1 : 0) + (pressed ? down : 0)
    }
    /// The colour to fill over the control's shape, nil at rest. Inside `draw` (it resolves the theme there).
    public func wash(_ tone: Tone = .surface) -> NSColor? {
        let alpha = strength(tone), token = tone == .surface ? Theme.text : Theme.onPrimary
        return alpha > 0 ? (token.usingColorSpace(.sRGB) ?? token).withAlphaComponent(alpha) : nil
    }
    /// Fills `path` with the wash, if any.
    public func fill(_ path: NSBezierPath, _ tone: Tone = .surface) {
        guard let color = wash(tone) else { return }
        color.setFill(); path.fill()
    }
    /// `rest` at rest, `over` under the pointer or pressed (text and lines that darken on hover). Inside `draw`.
    public func blend(_ rest: NSColor, _ over: NSColor) -> NSColor {
        let fraction = enabled ? max(eased, pressed ? 1 : 0) : 0
        guard fraction > 0, let a = rest.usingColorSpace(.sRGB), let b = over.usingColorSpace(.sRGB) else { return rest }
        return a.blended(withFraction: fraction, of: b) ?? over
    }
}
