import AppKit

/// What the notch shows while it opens or folds: what was seen gives way to what comes, as much of one as is missing of the
/// other, so no frame is dark. What comes waits until it fits; what leaves shrinks with the panel: nothing is cut at the sides.
/// The notch is always pure black: a black veil is a fade.
final class NotchFade {
    let cover = CALayer(), veil = CALayer(), ghost = CALayer()
    /// Over the whole notch: what is not in place yet would peep out by its round corners.
    let shape = CAShapeLayer()
    /// Seconds since the notch was told to open or fold.
    private(set) var elapsed = 0.0
    /// How much shows of what comes; the rest is of what leaves.
    private(set) var coming = 0.0
    private let opening: Bool, size: NSSize, shrinks: Bool
    private var fitsAt: Double?
    static let length = 0.14
    /// `picture`: what is on the screen now, light on nothing.
    /// `shrinks`: with the panel, as what was open. Turned back half way in a session it does not: its folded row is where the new one comes.
    init(_ picture: CGImage?, size: NSSize, scale: CGFloat, opening: Bool, shrinks: Bool) {
        self.opening = opening; self.size = size; self.shrinks = shrinks
        for layer in [cover, veil, ghost] {
            layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "transform": NSNull()]; layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        }
        cover.zPosition = 1000; cover.masksToBounds = true; shape.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull()]
        veil.backgroundColor = Theme.black.cgColor; ghost.contents = picture; ghost.contentsScale = scale; ghost.bounds.size = size
        cover.addSublayer(veil); cover.addSublayer(ghost)
    }
    /// Laid over `bounds` (flipped: it hangs from the top) at `seconds`; false once it is over. `content`: the width of what comes.
    func step(_ seconds: Double, in bounds: NSRect, content: CGFloat, outline: CGPath) -> Bool {
        elapsed = seconds
        if fitsAt == nil, !opening || bounds.width >= content { fitsAt = seconds }
        coming = max(coming, fitsAt.map { min(1, (seconds - $0) / Self.length) } ?? 0)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.frame = bounds; shape.path = outline
        for layer in [cover, veil] { layer.bounds = CGRect(origin: .zero, size: bounds.size) }
        cover.position = CGPoint(x: bounds.midX, y: 0)
        for layer in [veil, ghost] { layer.position = CGPoint(x: bounds.width / 2, y: 0) }
        let shrink = shrinks ? min(1, bounds.width / max(1, size.width)) : 1; ghost.transform = CATransform3DMakeScale(shrink, shrink, 1)
        veil.opacity = Float(1 - coming); ghost.opacity = Float(1 - coming)
        CATransaction.commit()
        return coming < 1
    }
    /// `rep`'s light without its black: over something else, only what is drawn covers it.
    static func light(_ rep: NSBitmapImageRep) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let image = rep.cgImage,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for at in stride(from: 0, to: image.width * image.height * 4, by: 4) { data[at + 3] = max(data[at], data[at + 1], data[at + 2]) }
        return context.makeImage()
    }
}

extension ShellNotchView {
    /// What is seen at this very moment, a fade under way included.
    func seen() -> NSBitmapImageRep? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        if let fade, let context = NSGraphicsContext(bitmapImageRep: rep) {
            context.cgContext.translateBy(x: 0, y: bounds.height); context.cgContext.scaleBy(x: 1, y: -1); fade.cover.render(in: context.cgContext)
            context.flushGraphics()
        }
        return rep
    }
    /// Just before it opens or folds. Turned back half way, it goes on from what was seen.
    func beginFade(opening: Bool) {
        let rep = seen(), turned = fade != nil; endFade()
        guard let host = layer, let rep else { return }
        let fade = NotchFade(NotchFade.light(rep), size: bounds.size, scale: window?.backingScaleFactor ?? 2, opening: opening, shrinks: !opening && !(turned && state.sessionActive))
        self.fade = fade; host.addSublayer(fade.cover); host.mask = fade.shape
        // Whatever happens to the spring, the notch is never left under the veil.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak fade] in if let self, let fade, self.fade === fade { endFade() } }
    }
    func stepFade(_ seconds: Double) {
        guard let fade else { return }
        if !fade.step(seconds, in: bounds, content: state.isOpen ? contentWidth : 0, outline: outline.cgPath) { endFade() }
    }
    func endFade() {
        guard let fade else { return }
        fade.cover.removeFromSuperlayer(); if layer?.mask === fade.shape { layer?.mask = nil }; self.fade = nil
    }
}
