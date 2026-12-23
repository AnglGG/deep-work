import AppKit

/// The notch's controls, over what it draws itself. A press between them is the notch's.
final class NotchStage: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { let hit = super.hitTest(point); return hit === self ? nil : hit }
}

/// What the notch shows while it opens or folds: what was seen gives way to what comes, as much of one as is missing of the
/// other, so no frame is dark. Opening, what comes is the notch itself, there from the start and as wide as the panel is at each
/// moment; folding, what leaves shrinks with it: nothing is cut at the sides. The notch is always pure black: a black veil is a fade.
final class NotchFade {
    let cover = CALayer(), veil = CALayer(), ghost = CALayer()
    /// Over the whole notch: what is not in place yet would peep out by its round corners.
    let shape = CAShapeLayer()
    /// Seconds since the notch was told to open or fold.
    private(set) var elapsed = 0.0
    /// How much shows of what comes; the rest is of what leaves.
    private(set) var coming: Double
    /// How big what comes is, of what it will be: opening, its controls and its own drawing shrink around the middle of the top.
    private(set) var reach = 1.0
    /// What comes is still smaller than it will be: its circles are not yet where they are seen.
    var small: Bool { reach < 0.95 }
    let opening: Bool
    private let start: Double, size: NSSize, shrinks: Bool, width: CGFloat
    static let length = 0.16
    /// `picture`: what is on the screen now, light on nothing. `width`: the panel's, once open or folded.
    /// `shrinks`: with the panel, as what was open. Turned back half way in a session it does not: its folded row is where the new one comes.
    /// `start`: how much of what comes was already showing.
    init(_ picture: CGImage?, size: NSSize, scale: CGFloat, opening: Bool, shrinks: Bool, start: Double, width: CGFloat) {
        self.opening = opening; self.size = size; self.shrinks = shrinks; self.start = start; coming = start; self.width = max(1, width)
        for layer in [cover, veil, ghost] {
            layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "transform": NSNull(),
                             "hidden": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]; layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        }
        cover.zPosition = 1000; cover.masksToBounds = true; shape.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull()]
        veil.backgroundColor = Theme.black.cgColor; ghost.contents = picture; ghost.contentsScale = scale; ghost.bounds.size = size
        cover.addSublayer(veil); cover.addSublayer(ghost)
    }
    /// Laid over `bounds` (flipped: it hangs from the top), with the controls of `stage`, at `seconds`; false once it is over: all has come, and at its size.
    func step(_ seconds: Double, in bounds: NSRect, stage: CALayer?, outline: CGPath) -> Bool {
        elapsed = seconds
        coming = max(coming, min(1, start + seconds / Self.length))
        reach = opening ? min(1, bounds.width / width) : 1
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.frame = bounds; shape.path = outline
        for layer in [cover, veil] { layer.bounds = CGRect(origin: .zero, size: bounds.size) }
        for layer in [cover, veil, ghost] { layer.position = CGPoint(x: bounds.width / 2, y: 0) }
        if let stage {
            let anchor = CGPoint(x: stage.anchorPoint.x * bounds.width, y: stage.anchorPoint.y * bounds.height), rest = 1 - reach
            stage.sublayerTransform = CATransform3DMakeAffineTransform(CGAffineTransform(a: reach, b: 0, c: 0, d: reach, tx: (bounds.width / 2 - anchor.x) * rest, ty: -anchor.y * rest))
        }
        let shrink = shrinks ? min(1, bounds.width / max(1, size.width)) : 1; ghost.transform = CATransform3DMakeScale(shrink, shrink, 1)
        veil.opacity = Float(1 - coming); ghost.opacity = Float(1 - coming)
        CATransaction.commit()
        return coming < 1 || reach < 0.998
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
    struct Leaving { let picture: CGImage?, size: NSSize, shrinks: Bool, start: Double }
    /// What is seen at this very moment, a fade under way included unless `clean`.
    func seen(clean: Bool = false) -> NSBitmapImageRep? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep, cover: !clean); return rep
    }
    /// AppKit draws a view's plain layers under its subviews, wherever they are on the screen: the fade is left out, and laid over all after.
    func cacheDisplay(in rect: NSRect, to rep: NSBitmapImageRep, cover: Bool) {
        guard let fade else { return cacheDisplay(in: rect, to: rep) }
        fade.cover.isHidden = true; cacheDisplay(in: rect, to: rep); fade.cover.isHidden = false
        guard cover, let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        context.cgContext.translateBy(x: 0, y: bounds.height); context.cgContext.scaleBy(x: 1, y: -1); fade.cover.render(in: context.cgContext)
        context.flushGraphics()
    }
    /// Just before it opens or folds. Turned back half way, it goes on from what was seen: an opening from folded runs backwards
    /// (what was coming leaves, shrinking, over the folded row in its place); anything else, from a picture of both.
    /// No transaction of its own, here nor in `endFade`: it reaches the screen with what the notch draws next. Alone, a frame could show it bare
    /// between one fade and the next.
    func beginFade(to next: ShellNotchState) {
        let under = fade, back = !next.isOpen && fromFolded && under?.opening == true
        let rep = seen(clean: back)
        endFade(); fromFolded = next.isOpen && under == nil
        guard let rep else { return }
        leaving = Leaving(picture: NotchFade.light(rep), size: bounds.size, shrinks: !next.isOpen && (back || under == nil || !state.sessionActive), start: back ? 1 - under!.coming : 0)
    }
    /// Once the state is the new one.
    func startFade() {
        defer { leaving = nil }
        guard let leaving, let host = layer else { return }
        let fade = NotchFade(leaving.picture, size: leaving.size, scale: window?.backingScaleFactor ?? 2, opening: state.isOpen, shrinks: leaving.shrinks, start: leaving.start, width: state.width)
        self.fade = fade; host.addSublayer(fade.cover); host.mask = fade.shape
        stepFade(0)
        // Whatever happens to the spring, the notch is never left under the veil.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak fade] in if let self, let fade, self.fade === fade { endFade() } }
    }
    func stepFade(_ seconds: Double) {
        guard let fade else { return }
        if !fade.step(seconds, in: bounds, stage: stage.layer, outline: outline.cgPath) { endFade() }
    }
    func endFade() {
        guard let fade else { return }
        fade.cover.removeFromSuperlayer(); stage.layer?.sublayerTransform = CATransform3DIdentity; if layer?.mask === fade.shape { layer?.mask = nil }
        self.fade = nil; needsDisplay = true
    }
}
