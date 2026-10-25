import AppKit

@MainActor final class SoundSwitch: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        SoundFocus.draw(self)
        let color: NSColor = isEnabled ? .labelColor : .tertiaryLabelColor
        title.draw(at: NSPoint(x: 0, y: bounds.midY - 7), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: color])
        let rect = NSRect(x: bounds.width - 30, y: bounds.midY - 9, width: 30, height: 18)
        (state == .on ? NSColor.labelColor : NSColor.separatorColor).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + (state == .on ? 16 : 2), y: rect.minY + 2, width: 14, height: 14)).fill()
    }
}
