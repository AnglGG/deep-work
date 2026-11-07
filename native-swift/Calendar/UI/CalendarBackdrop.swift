import AppKit

enum CalendarBackdrop {
    static func color(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
    static func draw(_ bounds: NSRect, dark: Bool) {
        let context = NSGraphicsContext.current!.cgContext
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1).cgColor
        }
        let colors = [dark ? rgb(37, 37, 38) : rgb(255, 255, 255),
                      dark ? rgb(17, 17, 17) : rgb(250, 250, 250),
                      dark ? rgb(9, 9, 10) : rgb(233, 233, 233)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.53, 1])!
        context.saveGState()
        context.translateBy(x: bounds.width * 0.5, y: bounds.height * 0.12)
        context.scaleBy(x: bounds.width * 0.95, y: bounds.height * 0.65)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                  endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
        context.restoreGState()
    }
}
