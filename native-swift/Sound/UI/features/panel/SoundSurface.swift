import AppKit

@MainActor final class SoundSurface: NSView {
    var dividers: [CGFloat] = []
    override var isFlipped: Bool { true }
    // Absorb panel padding and labels instead of bubbling to the Shell's outside dismissal.
    override func mouseDown(with event: NSEvent) {}
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = 14; shadow.shadowOffset = NSSize(width: 0, height: -5); shadow.set()
        NSColor(white: dark ? 29/255 : 239/255, alpha: 1).setFill()
        let surface = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        surface.fill()
        NSShadow().set()
        NSColor.separatorColor.setStroke(); surface.lineWidth = 1; surface.stroke()
        for y in dividers { NSColor.separatorColor.setFill(); NSRect(x: 14, y: y, width: bounds.width - 28, height: 1).fill() }
    }
}
@MainActor class FlippedSoundView: NSView { override var isFlipped: Bool { true } }
