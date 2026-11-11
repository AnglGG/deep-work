import AppKit

@MainActor enum SoundFocus {
    static func draw(_ view: NSView) {
        guard view.window?.firstResponder === view else { return }
        NSColor.labelColor.setStroke()
        let path = NSBezierPath(continuousRect: view.bounds.insetBy(dx: 2, dy: 2), radius: 5)
        path.lineWidth = 1.5; path.stroke()
    }
}
