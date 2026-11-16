import AppKit

// Deep Work icon: a tunnel of wells stepping down towards a glowing lime core.
// Body follows Apple's macOS grid: 824 px rounded body on a 1024 canvas.
let output = CommandLine.arguments[1]
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let context = NSGraphicsContext.current!.cgContext
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 0xff) / 255, CGFloat(hex >> 8 & 0xff) / 255,
                                           CGFloat(hex & 0xff) / 255, alpha])!
}

func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { color($0.0, $0.1) } as CFArray,
               locations: stops.map { $0.2 })!
}

func disc(_ center: CGPoint, _ radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
           transform: nil)
}

// Apple's icon outline: 185 px corners on the 824 px body (scaled for insets).
func squircle(_ rect: CGRect) -> CGPath {
    let radius = 185 * rect.width / 824
    return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// Soft shadow cast inside a shape, as if its edge were a lip above it.
func innerShadow(_ shape: CGPath, offset: CGSize, blur: CGFloat, _ shade: CGColor) {
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let outside = CGMutablePath()
    outside.addRect(shape.boundingBox.insetBy(dx: -400, dy: -400))
    outside.addPath(shape)
    context.setShadow(offset: offset, blur: blur, color: shade)
    context.addPath(outside)
    context.setFillColor(color(0x000000))
    context.fillPath(using: .evenOdd)
    context.restoreGState()
}

let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let body = squircle(bodyRect)
let lime: UInt32 = 0xC8F53C

// Body: porcelain white with a soft overhead light and the standard drop shadow.
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.28))
context.addPath(body)
context.setFillColor(color(0xF2F2F3))
context.fillPath()
context.restoreGState()
context.saveGState()
context.addPath(body)
context.clip()
context.drawLinearGradient(gradient([(0xFFFFFF, 1, 0), (0xF6F6F7, 1, 0.55), (0xE7E7E9, 1, 1)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
context.drawRadialGradient(gradient([(0xFFFFFF, 0.08, 0), (0xFFFFFF, 0, 1)]),
                           startCenter: CGPoint(x: 512, y: 900), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 900), endRadius: 560, options: [])
context.restoreGState()

// Wells: each step is smaller, darker and lower, so the eye travels down the tunnel.
let top = CGPoint(x: 512, y: 548)
let wells: [(radius: CGFloat, drop: CGFloat, fill: UInt32)] = [
    (330, 0, 0x1E1E20),
    (262, 44, 0x151516),
    (200, 80, 0x0D0D0E),
    (146, 106, 0x060607),
]
let corePoint = CGPoint(x: top.x, y: top.y - 120)
let coreRadius: CGFloat = 84
for (index, well) in wells.enumerated() {
    let center = CGPoint(x: top.x, y: top.y - well.drop)
    let shape = disc(center, well.radius)
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.setFillColor(color(well.fill))
    context.fill(bodyRect)
    // The core lights the lower walls of the tunnel, stronger in the deeper steps.
    let strength = 0.05 + 0.05 * CGFloat(index)
    context.drawRadialGradient(gradient([(lime, strength, 0), (lime, 0, 1)]),
                               startCenter: corePoint, startRadius: coreRadius,
                               endCenter: corePoint, endRadius: well.radius * 1.15, options: [])
    context.restoreGState()
    innerShadow(shape, offset: CGSize(width: 0, height: -16), blur: 26, color(0x000000, 0.75))
    // Fine highlight on the lower lip, the edge facing the overhead light.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.addPath(disc(CGPoint(x: center.x, y: center.y + 5), well.radius))
    context.setLineWidth(6)
    context.setStrokeColor(color(0xFFFFFF, 0.09))
    context.strokePath()
    context.restoreGState()
}

// Lime core: emissive glow, spherical shading and a soft highlight.
context.saveGState()
context.setShadow(offset: .zero, blur: 90, color: color(lime, 0.6))
context.addPath(disc(corePoint, coreRadius))
context.setFillColor(color(lime))
context.fillPath()
context.restoreGState()
context.saveGState()
context.addPath(disc(corePoint, coreRadius))
context.clip()
context.drawRadialGradient(gradient([(0xF2FFB0, 1, 0), (0xD4FA4E, 1, 0.45), (0x9CCB12, 1, 1)]),
                           startCenter: CGPoint(x: corePoint.x - 22, y: corePoint.y + 30), startRadius: 0,
                           endCenter: corePoint, endRadius: coreRadius, options: [.drawsAfterEndLocation])
context.restoreGState()
context.saveGState()
context.addPath(disc(corePoint, coreRadius))
context.clip()
context.drawRadialGradient(gradient([(0xFFFFFF, 0.35, 0), (0xFFFFFF, 0, 1)]),
                           startCenter: CGPoint(x: corePoint.x - 24, y: corePoint.y + 34), startRadius: 0,
                           endCenter: CGPoint(x: corePoint.x - 24, y: corePoint.y + 34), endRadius: 46, options: [])
context.restoreGState()

// Glass rim: bright at the top, fading down, darker at the bottom so the body holds its edge on a light Dock.
context.saveGState()
context.addPath(squircle(bodyRect.insetBy(dx: 2, dy: 2)))
context.setLineWidth(5)
context.replacePathWithStrokedPath()
context.clip()
context.drawLinearGradient(gradient([(0xFFFFFF, 0.9, 0), (0x000000, 0.04, 0.5), (0x000000, 0.10, 1)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
context.restoreGState()

// Fine grain removes gradient banding on large displays.
context.saveGState()
context.addPath(body)
context.clip()
var generator = SystemRandomNumberGenerator()
for _ in 0..<60000 {
    let x = CGFloat(Int.random(in: 100..<924, using: &generator))
    let y = CGFloat(Int.random(in: 100..<924, using: &generator))
    context.setFillColor(color(Bool.random(using: &generator) ? 0xFFFFFF : 0x000000, 0.025))
    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
}
context.restoreGState()

NSGraphicsContext.current = nil
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
