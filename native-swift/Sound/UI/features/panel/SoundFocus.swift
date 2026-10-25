import AppKit

@MainActor enum SoundFocus {
    static func draw(_ view: NSView) {
        guard view.window?.firstResponder === view else { return }
        NSColor.labelColor.setStroke()
        let path = NSBezierPath(roundedRect: view.bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5)
        path.lineWidth = 1.5; path.stroke()
    }
}
