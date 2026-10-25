import AppKit

@MainActor final class SoundCheckbox: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        SoundFocus.draw(self)
        NSColor.secondaryLabelColor.setStroke()
        let rect = NSRect(x: 1, y: bounds.midY - 5.5, width: 11, height: 11)
        let border = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        border.lineWidth = 1.5; border.stroke()
        if state == .on {
            NSColor.labelColor.setStroke()
            let tick = NSBezierPath(); tick.move(to: NSPoint(x: 3, y: bounds.midY))
            tick.line(to: NSPoint(x: 6, y: bounds.midY + 3)); tick.line(to: NSPoint(x: 10, y: bounds.midY - 3))
            tick.lineWidth = 1.5; tick.stroke()
        }
        title.draw(at: NSPoint(x: 20, y: bounds.midY - 7), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
    }
}
