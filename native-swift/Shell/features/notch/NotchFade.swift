import AppKit

/// What the notch shows while it opens or folds: what was seen gives way to what comes, as much of one as is missing of the
/// other, so no frame is dark. Opening, what comes is there from the start, already as it will be, as wide as the panel is at each
/// moment; folding, what leaves shrinks with it: nothing is cut at the sides. The notch is always pure black: a black veil is a fade.
final class NotchFade {
    let cover = CALayer(), veil = CALayer(), ghost = CALayer(), arrival = CALayer()
    /// Over the whole notch: what is not in place yet would peep out by its round corners.
    let shape = CAShapeLayer()
    /// Seconds since the notch was told to open or fold.
    private(set) var elapsed = 0.0
    /// How much shows of what comes; the rest is of what leaves.
    private(set) var coming: Double
    /// What comes is still smaller than it will be: its circles are not yet where they are seen.
    private(set) var small = false
    private let start: Double, size: NSSize, shrinks: Bool, whole: NSSize?, arriving: CGImage?
    static let length = 0.16
    /// `picture`: what is on the screen now, light on nothing.
    /// `shrinks`: with the panel, as what was open. Turned back half way in a session it does not: its folded row is where the new one comes.
    /// `arriving`: what comes, at its full size; nil when it is drawn in its place from the start (folding).
    /// `start`: how much of what comes was already showing.
    init(_ picture: CGImage?, size: NSSize, scale: CGFloat, shrinks: Bool, start: Double = 0, arriving: (picture: CGImage, size: NSSize)?) {
        self.start = start; coming = start; self.size = size; self.shrinks = shrinks; whole = arriving?.size; self.arriving = arriving?.picture
        for layer in [cover, veil, ghost, arrival] {
            layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "transform": NSNull()]; layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        }
        cover.zPosition = 1000; cover.masksToBounds = true; shape.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull()]
        veil.backgroundColor = Theme.black.cgColor; ghost.contents = picture; ghost.contentsScale = scale; ghost.bounds.size = size
        arrival.contents = arriving?.picture; arrival.contentsScale = scale; arrival.bounds.size = arriving?.size ?? .zero
        cover.addSublayer(veil); cover.addSublayer(ghost); cover.addSublayer(arrival)
    }
    /// What was coming, to leave as it came.
    var back: (picture: CGImage?, size: NSSize)? { whole.map { (arriving, $0) } }
    /// Laid over `bounds` (flipped: it hangs from the top) at `seconds`; false once it is over: all has come, and at its size.
    func step(_ seconds: Double, in bounds: NSRect, outline: CGPath) -> Bool {
        elapsed = seconds
        coming = max(coming, min(1, start + seconds / Self.length))
        let reach = whole.map { min(1, bounds.width / $0.width) } ?? 1
        small = reach < 0.95
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.frame = bounds; shape.path = outline
        for layer in [cover, veil] { layer.bounds = CGRect(origin: .zero, size: bounds.size) }
        cover.position = CGPoint(x: bounds.midX, y: 0)
        for layer in [veil, ghost, arrival] { layer.position = CGPoint(x: bounds.width / 2, y: 0) }
        let shrink = shrinks ? min(1, bounds.width / max(1, size.width)) : 1; ghost.transform = CATransform3DMakeScale(shrink, shrink, 1)
        arrival.transform = CATransform3DMakeScale(reach, reach, 1); arrival.opacity = Float(coming)
        veil.opacity = whole == nil ? Float(1 - coming) : 1; ghost.opacity = Float(1 - coming)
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
    /// Just before it opens or folds. Turned back half way, it goes on from what was seen: an opening from folded runs backwards
    /// (what was coming leaves, shrinking, over the folded row in its place); anything else, from a picture of both.
    func beginFade(to next: ShellNotchState) {
        let under = fade, opening = next.isOpen
        if !opening, fromFolded, let under, let back = under.back { endFade(); fromFolded = false; leaving = Leaving(picture: back.picture, size: back.size, shrinks: true, start: 1 - under.coming); return }
        let rep = seen(); endFade(); fromFolded = opening && under == nil
        guard let rep else { return }
        leaving = Leaving(picture: NotchFade.light(rep), size: bounds.size, shrinks: !opening && !(under != nil && state.sessionActive), start: 0)
    }
    /// Once the state is the new one: what comes can be drawn.
    func startFade() {
        defer { leaving = nil }
        guard let leaving, let host = layer else { return }
        let fade = NotchFade(leaving.picture, size: leaving.size, scale: window?.backingScaleFactor ?? 2, shrinks: leaving.shrinks, start: leaving.start, arriving: state.isOpen ? arriving() : nil)
        self.fade = fade; host.addSublayer(fade.cover); host.mask = fade.shape
        // Whatever happens to the spring, the notch is never left under the veil.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak fade] in if let self, let fade, self.fade === fade { endFade() } }
    }
    /// The open notch as it will be, laid out at its full size for a moment that nobody sees.
    private func arriving() -> (picture: CGImage, size: NSSize)? {
        let size = NSSize(width: state.width, height: state.height), now = frame.size
        setFrameSize(size); layoutSubtreeIfNeeded(); defer { setFrameSize(now); needsLayout = true }
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        return NotchFade.light(rep).map { ($0, size) }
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
