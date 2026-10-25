import AppKit

final class ReferenceHost: NSView {
    var dark = false
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let context = NSGraphicsContext.current!.cgContext
        func color(_ value: CGFloat) -> CGColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1).cgColor }
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color(dark ? 0.145 : 1), color(dark ? 0.067 : 0.98), color(dark ? 0.036 : 0.914)] as CFArray,
            locations: [0, 0.53, 1])!
        context.saveGState(); context.translateBy(x: bounds.width * 0.5, y: bounds.height * 0.12)
        context.scaleBy(x: bounds.width * 0.95, y: bounds.height * 0.65)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
        context.restoreGState()
    }
}
func compareReference(_ native: URL, _ reference: URL, _ rect: CGRect, _ output: URL) throws {
    let actual = NSBitmapImageRep(data: try Data(contentsOf: native))!
    let expected = NSBitmapImageRep(data: try Data(contentsOf: reference))!
    var sum = 0.0, count = 0
    for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: 4) {
        for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 4) {
            let a = actual.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
            let b = expected.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
            sum += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
            count += 3
        }
    }
    let report: [String: Any] = ["native": native.path, "reference": reference.path, "cropPixels": [rect.minX, rect.minY, rect.width, rect.height],
        "meanAbsoluteChannelDifference": sum / Double(count), "automaticVisualParityClaim": false,
        "scope": "Content viewport; Shell chrome excluded. Fixed nine-record fixture matches legacy visual scenario."]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output)
}
