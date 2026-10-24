import AppKit

extension SessionScreen {
    public override func draw(_ dirtyRect: NSRect) {
        SessionBackdrop.draw(bounds, dark: dark)
        let muted = SessionStyle.color(dark ? 0.667 : 0.38)
        let compact = bounds.height <= 580
        let total = Int(reading.records().reduce(0) { $0 + $1.elapsedMs } / 60000)
        SessionStyle.text("Hoy \(total) min profundo", in: NSRect(x: 32, y: compact ? 3 : 11, width: 170, height: 17), size: 11, color: muted)
        SessionStyle.text("\(total) min total", in: NSRect(x: 32, y: compact ? 20 : 28, width: 170, height: 17), size: 11, color: muted)
        let navWidth: CGFloat = compact ? 190 : 208
        let navLeft = bounds.width - 32 - 40 - navWidth
        let nav = NSRect(x: navLeft, y: compact ? 2 : 10, width: navWidth, height: 32)
        SessionStyle.color(dark ? 0.114 : 0.937).setFill()
        NSBezierPath(roundedRect: nav, xRadius: 16, yRadius: 16).fill()
        let selection = NSRect(x: nav.minX + 2, y: nav.minY + 2, width: compact ? 51 : 57, height: 28)
        NSGradient(starting: SessionStyle.color(dark ? 0.188 : 1), ending: SessionStyle.color(dark ? 0.141 : 0.94))!
            .draw(in: NSBezierPath(roundedRect: selection, xRadius: 14, yRadius: 14), angle: 90)
        for (index, title) in ["Sesión", "Historial", "Calendario"].enumerated() {
            let widths: [CGFloat] = compact ? [51, 61, 70] : [57, 65, 78]
            let x = nav.minX + 2 + widths.prefix(index).reduce(0, +) + CGFloat(index * 2)
            SessionStyle.text(title, in: NSRect(x: x, y: nav.minY + 9, width: widths[index], height: 16),
                size: 11, color: muted, centered: true)
        }
        SessionStyle.text("⋯", in: NSRect(x: bounds.width - 56, y: nav.minY, width: 32, height: 32), size: 20, color: muted, centered: true)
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
        let footer = NSRect(x: bounds.midX - 56, y: bounds.height - (compact ? 67 : 73), width: 112, height: 34)
        NSGradient(starting: SessionStyle.color(dark ? 0.188 : 1), ending: SessionStyle.color(dark ? 0.141 : 0.94))!
            .draw(in: NSBezierPath(roundedRect: footer, xRadius: 17, yRadius: 17), angle: 90)
        SessionStyle.text("♪ Música      ⌄", in: footer.offsetBy(dx: 0, dy: 9), size: 11, color: muted, centered: true)
        SessionStyle.text(message, in: NSRect(x: completionID == nil ? 20 : bounds.midX - 180,
            y: bounds.height - 30, width: completionID == nil ? bounds.width - 40 : 180, height: 24),
                          size: 11, color: muted, centered: true)
    }
}
