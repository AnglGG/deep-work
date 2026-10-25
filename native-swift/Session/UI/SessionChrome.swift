import AppKit

extension SessionScreen {
    func drawReferenceChrome(muted: NSColor, compact: Bool) {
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
        let footer = NSRect(x: bounds.midX - 56, y: bounds.height - (compact ? 67 : 73), width: 112, height: 34)
        NSGradient(starting: SessionStyle.color(dark ? 0.188 : 1), ending: SessionStyle.color(dark ? 0.141 : 0.94))!
            .draw(in: NSBezierPath(roundedRect: footer, xRadius: 17, yRadius: 17), angle: 90)
        SessionStyle.color(dark ? 0.2 : 0.9).setStroke()
        let separator = NSBezierPath()
        separator.move(to: NSPoint(x: footer.maxX - 34, y: footer.minY))
        separator.line(to: NSPoint(x: footer.maxX - 34, y: footer.maxY))
        separator.stroke()
        SessionStyle.text("♪ Música      ⌄", in: footer.offsetBy(dx: 0, dy: 9), size: 11, color: muted, centered: true)
    }
}
