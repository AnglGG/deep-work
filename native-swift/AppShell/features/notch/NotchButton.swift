import AppKit

final class NotchButton: NSButton {
    var prominent = false
    var caption = ""
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSRect(x: (bounds.width - 32) / 2, y: 0, width: 32, height: 32)
        (prominent ? NSColor.white : NSColor(calibratedWhite: 0.14, alpha: 1)).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let tint: NSColor = prominent ? .black : .white
        let symbol = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
        symbol?.draw(in: circle.insetBy(dx: 9, dy: 9), from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.4,
                     respectFlipped: true, hints: nil)
        let style = NSMutableParagraphStyle(); style.alignment = .center
        (caption as NSString).draw(in: NSRect(x: 0, y: 36, width: bounds.width, height: 13), withAttributes: [
            .font: NSFont.systemFont(ofSize: 8.5), .foregroundColor: NSColor.white.withAlphaComponent(0.6), .paragraphStyle: style])
        if window?.firstResponder === self { NSColor.white.setStroke(); NSBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2)).stroke() }
    }
}
