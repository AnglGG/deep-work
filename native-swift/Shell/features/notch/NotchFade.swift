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
    private let start: Double, size: NSSize, width: CGFloat, from: Double
    static let length = 0.16
    /// `picture`: what leaves, light on nothing, `size` big: opening, all that was seen; folding, only what the notch drew itself, and its
    /// controls, `from` as big as they were, leave with it. `width`: the panel's, once open.
    /// `start`: how much of what comes was already showing.
    init(_ picture: CGImage?, size: NSSize, scale: CGFloat, opening: Bool, start: Double, from: Double, width: CGFloat) {
        self.opening = opening; self.size = size; self.start = start; coming = start; self.from = from; self.width = max(1, width)
        for layer in [cover, veil, ghost] {
            layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "transform": NSNull(),
                             "hidden": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]; layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        }
        // Opening it is over the controls that come; folding, under those that leave.
        cover.zPosition = opening ? 1000 : 0
        cover.name = "fade"; cover.masksToBounds = true; shape.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]
        veil.backgroundColor = Theme.black.cgColor; ghost.contents = picture; ghost.contentsScale = scale; ghost.bounds.size = size
        cover.addSublayer(veil); cover.addSublayer(ghost)
    }
    /// Laid over `bounds` (flipped: it hangs from the top), with the controls in `stage`, at `seconds`; false once it is over: all has come, and at its size.
    func step(_ seconds: Double, in bounds: NSRect, stage: NSView, outline: CGPath) -> Bool {
        elapsed = seconds
        coming = max(coming, min(1, start + seconds / Self.length))
        reach = opening ? min(1, bounds.width / width) : 1
        let shrink = opening ? 1 : min(1, bounds.width / max(1, size.width))
        shape.frame = bounds; shape.path = outline
        for layer in [cover, veil] { layer.bounds = CGRect(origin: .zero, size: bounds.size) }
        for layer in [cover, veil, ghost] { layer.position = CGPoint(x: bounds.width / 2, y: 0) }
        if let layer = stage.layer {
            // Around the middle of the top. Those that leave stay where they were laid out, in a panel `size` wide.
            let anchor = CGPoint(x: layer.anchorPoint.x * bounds.width, y: layer.anchorPoint.y * bounds.height), scale = opening ? reach : from * shrink
            let middle = opening ? bounds.width / 2 : size.width / 2
            layer.sublayerTransform = CATransform3DMakeAffineTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                tx: bounds.width / 2 - anchor.x - (middle - anchor.x) * scale, ty: -anchor.y * (1 - scale)))
        }
        if !opening { stage.alphaValue = 1 - coming }
        ghost.transform = CATransform3DMakeScale(shrink, shrink, 1)
        veil.opacity = Float(1 - coming); ghost.opacity = Float(1 - coming)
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
    struct Leaving { let picture: CGImage?, size: NSSize, start: Double, from: Double }
    /// Folding, the controls stay as they were until they are gone.
    var leavesControls: Bool { fade?.opening == false }
    /// What is seen at this very moment, a fade under way included.
    func seen() -> NSBitmapImageRep? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheAll(in: bounds, to: rep); return rep
    }
    /// AppKit draws a view's plain layers under its subviews, wherever they are on the screen: opening, the fade is left out, and laid over all after.
    func cacheAll(in rect: NSRect, to rep: NSBitmapImageRep) {
        guard let fade, fade.opening else { return cacheDisplay(in: rect, to: rep) }
        fade.cover.isHidden = true; cacheDisplay(in: rect, to: rep); fade.cover.isHidden = false
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        context.cgContext.translateBy(x: 0, y: bounds.height); context.cgContext.scaleBy(x: 1, y: -1); fade.cover.render(in: context.cgContext)
        context.flushGraphics()
    }
    /// What the notch draws itself, on nothing: a few words, far less than a picture of all its controls.
    private func own() -> CGImage? {
        let scale = window?.backingScaleFactor ?? 2, wide = Int((bounds.width * scale).rounded(.up)), tall = Int((bounds.height * scale).rounded(.up))
        guard wide > 0, tall > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(tall)); context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        effectiveAppearance.performAsCurrentDrawingAppearance { drawContent() }
        return context.makeImage()
    }
    /// Just before it opens or folds. Folding, what was open leaves, shrinking, over the folded row in its place, also when it was still opening.
    /// Opening, it comes over a picture of what was seen.
    /// No transaction of its own, here, in `endFade` nor in `step`: it reaches the screen with what the notch draws next. Alone, a frame could show it bare
    /// between one fade and the next.
    func beginFade(to next: ShellNotchState) {
        if next.isOpen {
            let rep = seen(); endFade()
            leaving = Leaving(picture: rep.flatMap(NotchFade.light), size: bounds.size, start: 0, from: 1)
        } else {
            let under = fade, picture = own(); endFade()
            leaving = Leaving(picture: picture, size: bounds.size, start: 1 - (under?.coming ?? 1), from: under?.reach ?? 1)
        }
    }
    /// Once the state is the new one.
    func startFade() {
        defer { leaving = nil }
        guard let leaving, let host = layer else { return }
        let fade = NotchFade(leaving.picture, size: leaving.size, scale: window?.backingScaleFactor ?? 2, opening: state.isOpen, start: leaving.start, from: leaving.from, width: state.width)
        self.fade = fade; host.mask = fade.shape
        if !fade.opening, let above = stage.layer, above.superlayer === host { host.insertSublayer(fade.cover, below: above) } else { host.addSublayer(fade.cover) }
        stepFade(0)
        // Whatever happens to the spring, the notch is never left under the veil.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak fade] in if let self, let fade, self.fade === fade { endFade() } }
    }
    func stepFade(_ seconds: Double) {
        guard let fade else { return }
        if !fade.step(seconds, in: bounds, stage: stage, outline: outline.cgPath) {
            let gone = leavesControls; endFade()
            // Theirs again, light and size: hidden before anything is drawn.
            if gone { layoutSubtreeIfNeeded() }
        }
    }
    func endFade() {
        guard let fade else { return }
        fade.cover.removeFromSuperlayer(); stage.layer?.sublayerTransform = CATransform3DIdentity; stage.alphaValue = 1; if layer?.mask === fade.shape { layer?.mask = nil }
        if !fade.opening, !blockExpanded { blockList?.scrollToTop() }
        self.fade = nil; needsDisplay = true; needsLayout = true
    }
}
