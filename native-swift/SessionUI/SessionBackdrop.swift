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
        let context = NSGraphicsContext.current!.cgContext
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [NSColor.black.withAlphaComponent(0.30).cgColor, NSColor.clear.cgColor] as CFArray,
            locations: [0, 1])!
        context.saveGState()
        context.translateBy(x: bounds.width * 0.51, y: bounds.height * 0.94)
        context.scaleBy(x: bounds.width * 0.34, y: bounds.height * 0.085)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                  endCenter: .zero, endRadius: 1, options: [])
        context.restoreGState()
    }
}
