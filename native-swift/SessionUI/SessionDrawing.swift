import AppKit

extension SessionScreen {
    public override func draw(_ dirtyRect: NSRect) {
        SessionBackdrop.draw(bounds, dark: dark)
        let muted = SessionStyle.color(dark ? 0.667 : 0.38)
        let compact = bounds.height <= 580
        if chrome == .reference { drawReferenceChrome(muted: muted, compact: compact) }
        if reading.snapshot().active == nil, let mode = buttons["timer"] {
            SessionStyle.color(dark ? 0.08 : 0.97).setFill()
            NSBezierPath(roundedRect: NSRect(x: mode.frame.minX, y: mode.frame.minY,
                width: mode.frame.width * 2, height: mode.frame.height), xRadius: 18, yRadius: 18).fill()
        }
        if reading.snapshot().active == nil, let kind = buttons[configuration.kind] {
            muted.setStroke()
            let path = NSBezierPath()
            path.move(to: NSPoint(x: kind.frame.minX + 6, y: kind.frame.maxY - 7))
            path.line(to: NSPoint(x: kind.frame.maxX - 6, y: kind.frame.maxY - 7))
            path.stroke()
        }
        SessionStyle.text(message, in: NSRect(x: completionID == nil ? 20 : bounds.midX - 180,
            y: bounds.height - 30, width: completionID == nil ? bounds.width - 40 : 180, height: 24),
                          size: 11, color: muted, centered: true)
    }
}
