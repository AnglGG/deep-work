import AppKit

enum HistoryBackdrop {
    static func draw(_ bounds: NSRect, dark: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let colors = [HistoryStyle.color(dark ? 0.145 : 1).cgColor,
                      HistoryStyle.color(dark ? 0.067 : 0.98).cgColor,
                      HistoryStyle.color(dark ? 0.036 : 0.914).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.53, 1])!
        context.saveGState()
        context.translateBy(x: bounds.width * 0.5, y: bounds.height * 0.12)
        context.scaleBy(x: bounds.width * 0.95, y: bounds.height * 0.65)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                  endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
        context.restoreGState()
    }
}
