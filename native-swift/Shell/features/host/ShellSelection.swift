import AppKit
import QuartzCore

/// One capsule behind the navigation buttons. Buttons keep their immediate selected state and hit areas.
final class ShellSelection: NSView {
    var dark = false { didSet { if dark != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func move(to target: NSRect, animated: Bool) {
        Motion.stretchIndicator(self, to: target, animated: animated && Motion.canAnimate(self))
    }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSGradient(starting: ShellStyle.gray(dark ? 0.188 : 1), ending: ShellStyle.gray(dark ? 0.141 : 0.94))!.draw(in: path, angle: 90)
    }
}
