import AppKit

final class NotchButton: NSButton {
    var prominent = false
    /// «Terminar»: green, so ending a session is never mistaken for pausing it.
    var accent: NSColor?
    var caption = "" { didSet { if oldValue != caption { needsDisplay = true } } }
    /// The tabbed notch's compact form: a pill with the icon and the caption inline. A prominent pill («Pausar»,
    /// «Seguir») is the same muted pill a step stronger, never a white block on the black notch.
    var pill = false
    /// «Descartar»: the error colour, set apart from the other answers.
    var destructive = false
    override var isFlipped: Bool { true }
    static let pillFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    var pillWidth: CGFloat { ceil((caption as NSString).size(withAttributes: [.font: Self.pillFont]).width) + 12 + 6 + 2 * 12 }
    override func draw(_ dirtyRect: NSRect) {
        if pill { drawPill(); return }
        let circle = NSRect(x: (bounds.width - 32) / 2, y: 0, width: 32, height: 32)
        (accent ?? (prominent ? NSColor.white : NSColor(calibratedWhite: 0.14, alpha: 1))).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let tint: NSColor = prominent ? .black : .white
        let symbol = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
        symbol?.draw(in: circle.insetBy(dx: 9, dy: 9), from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.4,
                     respectFlipped: true, hints: nil)
        let style = NSMutableParagraphStyle(); style.alignment = .center
        (caption as NSString).draw(in: NSRect(x: 0, y: 35, width: bounds.width, height: 14), withAttributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: accent == nil ? .regular : .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(accent == nil ? 0.7 : 1), .paragraphStyle: style])
        if window?.firstResponder === self { NSColor.white.setStroke(); NSBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2)).stroke() }
    }
    private func drawPill() {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        let (fill, fillAlpha, ink): (NSColor, CGFloat, NSColor) =
            destructive ? (Theme.error, 0.16, Theme.error) : prominent ? (Theme.white, 0.22, Theme.white)
            : accent != nil ? (Theme.ok, 0.2, Theme.ok) : (Theme.white, 0.12, Theme.white)
        let alpha: CGFloat = isEnabled ? (isHighlighted ? 0.7 : 1) : 0.4
        fill.withAlphaComponent(fillAlpha * alpha).setFill(); shape.fill()
        let icon = NSRect(x: 12, y: (bounds.height - 12) / 2, width: 12, height: 12)
        image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [ink])))?
            .draw(in: icon, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
        (caption as NSString).draw(at: NSPoint(x: icon.maxX + 6, y: (bounds.height - 15) / 2), withAttributes: [
            .font: Self.pillFont, .foregroundColor: ink.withAlphaComponent(alpha)])
        if window?.firstResponder === self {
            ink.setStroke(); let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2 - 1, yRadius: bounds.height / 2 - 1)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}
