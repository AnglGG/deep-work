import AppKit

@MainActor final class SoundSurface: NSView {
    var sourceTrack = NSRect.zero
    var dividers: [CGFloat] = []
    override var isFlipped: Bool { true }
    static func fill(dark: Bool) -> NSColor { NSColor(white: dark ? 29/255 : 239/255, alpha: 1) }
    // Absorb panel padding and labels instead of bubbling to the Shell's outside dismissal.
    override func mouseDown(with event: NSEvent) {}
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        SoundSurface.fill(dark: dark).setFill()
        let surface = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        surface.fill()
        NSColor.separatorColor.setStroke(); surface.lineWidth = 1; surface.stroke()
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        NSBezierPath(roundedRect: sourceTrack, xRadius: 15, yRadius: 15).fill()
        for y in dividers { NSColor.separatorColor.setFill(); NSRect(x: 14, y: y, width: bounds.width - 28, height: 1).fill() }
    }
}
@MainActor class FlippedSoundView: NSView { override var isFlipped: Bool { true } }

/// Caret that ties the panel to the Música button it grows from; never takes clicks.
@MainActor final class SoundPointer: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: 0)); path.line(to: NSPoint(x: bounds.midX, y: bounds.height - 0.5))
        path.line(to: NSPoint(x: bounds.width, y: 0))
        SoundSurface.fill(dark: dark).setFill(); path.fill()
        NSColor.separatorColor.setStroke(); path.lineWidth = 1; path.stroke()
        SoundSurface.fill(dark: dark).setFill(); NSRect(x: 1, y: 0, width: bounds.width - 2, height: 1.5).fill()
    }
}
