import AppKit

enum SessionBackdrop {
    static func draw(_ bounds: NSRect, dark: Bool) {
        let context = NSGraphicsContext.current!.cgContext
        let colors = [SessionStyle.color(dark ? 0.145 : 1).cgColor,
                      SessionStyle.color(dark ? 0.067 : 0.98).cgColor,
                      SessionStyle.color(dark ? 0.036 : 0.914).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.53, 1])!
        context.saveGState()
        context.translateBy(x: bounds.width * 0.5, y: bounds.height * 0.12)
        context.scaleBy(x: bounds.width * 0.95, y: bounds.height * 0.65)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                  endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
        context.restoreGState()
    }
    static func dialShadow(_ bounds: NSRect) {
        // Legacy .dial.rendered:after: 20%/18% sides, 4% bottom/height, #0008, blur(9px).
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(8.0 / 15)
        shadow.shadowOffset = NSSize(width: -1000, height: 0)
        shadow.shadowBlurRadius = 18 // CSS blur(9px) is a 9pt Gaussian sigma.
        shadow.set()
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: 1000 + bounds.width * 0.2, y: bounds.height * 0.92,
            width: bounds.width * 0.62, height: bounds.height * 0.04)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
