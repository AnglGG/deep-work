import AppKit

/// What the notch shows while it opens or folds: what it had fades where it was, and what comes appears under it once there
/// is room, so no frame is empty, cut at the sides or out of place. The notch is always pure black: a black veil is a fade.
final class NotchFade {
    let cover = CALayer(), veil = CALayer(), ghost = CALayer()
    /// Over the whole notch: what is not in place yet would peep out by its round corners.
    let shape = CAShapeLayer()
    /// Seconds since the notch was told to open or fold.
    private(set) var elapsed = 0.0
    private let opening: Bool, from: Double
    /// How much shows of what leaves and of what comes, 0…1.
    private(set) var leaving = 1.0, coming = 0.0
    /// They cross half way, so it never goes dark. Opening, by then it is wide enough for its content; folding, what leaves is gone
    /// before it is too narrow for it.
    static let length = 0.22
    init(_ image: CGImage?, size: NSSize, scale: CGFloat, opening: Bool, from: Double) {
        self.opening = opening; self.from = from
        for layer in [cover, veil, ghost] { layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull()]; layer.anchorPoint = CGPoint(x: 0.5, y: 0) }
        cover.zPosition = 1000; cover.masksToBounds = true; shape.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull()]
        veil.backgroundColor = Theme.black.cgColor; ghost.contents = image; ghost.contentsScale = scale; ghost.bounds.size = size
        cover.addSublayer(veil); cover.addSublayer(ghost)
    }
    static func ramp(_ time: Double, _ start: Double, _ end: Double) -> Double { min(1, max(0, (time - start) / (end - start))) }
    /// Laid over `bounds` (flipped: it hangs from the top) at `seconds`; false once it is over.
    func step(_ seconds: Double, in bounds: NSRect, outline: CGPath) -> Bool {
        elapsed = seconds
        leaving = from * (1 - (opening ? Self.ramp(seconds, 0.06, 0.22) : Self.ramp(seconds, 0, 0.11)))
        coming = opening ? Self.ramp(seconds, 0.08, Self.length) : Self.ramp(seconds, 0, 0.13)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.frame = bounds; shape.path = outline
        for layer in [cover, veil] { layer.bounds = CGRect(origin: .zero, size: bounds.size) }
        cover.position = CGPoint(x: bounds.midX, y: 0)
        for layer in [veil, ghost] { layer.position = CGPoint(x: bounds.width / 2, y: 0) }
        veil.opacity = Float(1 - coming); ghost.opacity = Float(leaving)
        CATransaction.commit()
        return seconds < Self.length
    }
}

extension ShellNotchView {
    /// Taken as it is now, just before it opens or folds.
    func beginFade(opening: Bool) {
        let from = fade.map(\.coming) ?? 1
        endFade()
        guard let host = layer, bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.backingScaleFactor ?? 2
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        cacheDisplay(in: bounds, to: rep)
        let fade = NotchFade(rep.cgImage, size: bounds.size, scale: scale, opening: opening, from: from)
        self.fade = fade; host.addSublayer(fade.cover); host.mask = fade.shape; stepFade(0)
        // Whatever happens to the spring, the notch is never left under the veil.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak fade] in if let self, let fade, self.fade === fade { endFade() } }
    }
    func stepFade(_ seconds: Double) {
        guard let fade else { return }
        if !fade.step(seconds, in: bounds, outline: outline.cgPath) { endFade() }
    }
    func endFade() {
        guard let fade else { return }
        fade.cover.removeFromSuperlayer(); if layer?.mask === fade.shape { layer?.mask = nil }; self.fade = nil
    }
}
