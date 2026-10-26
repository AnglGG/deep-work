import AppKit

extension NativeDial {
    var contextFontSize: CGFloat { bounds.width > 300 ? 13 : 11 }
    var contextLines: [String] {
        if active { return [(paused ? "En pausa" : stopwatch ? "Transcurrido" : "Quedan"), kind.capitalized] }
        return [stopwatch ? "sin límite" : adjusting ? adjustmentLabel : ""]
    }
    func contextRect(line: Int) -> NSRect {
        let height: CGFloat = contextFontSize + 3
        let y = bounds.height * (active ? (line == 0 ? 0.665 : 0.725) : 0.68)
        // An inscribed circle leaves room inside the tilted Metal lens, including its optical edge.
        let radius = min(bounds.width, bounds.height) * 0.32
        let offset = y + height / 2 - bounds.height * 0.49
        let width = 2 * sqrt(max(0, radius * radius - offset * offset)) - 16
        return NSRect(x: bounds.midX - width / 2, y: y, width: width, height: height)
    }
    func drawOverlay() {
        if stopwatch {
            SessionStyle.color(0.7).setFill()
            for index in 0..<hours {
                NSBezierPath(ovalIn: NSRect(x: bounds.midX + CGFloat(index) * 8 - CGFloat(hours - 1) * 4 - 2.4,
                    y: bounds.height * 0.31, width: 4.8, height: 4.8)).fill()
            }
        }
        for (index, line) in contextLines.enumerated() {
            SessionStyle.text(line, in: contextRect(line: index), size: contextFontSize,
                color: SessionStyle.color(index == 0 ? 0.667 : 0.76), weight: index == 0 ? .regular : .medium, centered: true)
        }
    }
}
