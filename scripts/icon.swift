import AppKit

// Deep Work icon: the day as three blocks in the colours of its hours, the one under way lit.
// Usage: swift scripts/icon.swift OUT.png [ios]. On the Mac, an 824 px body on the 1024 canvas; on iOS, the whole square.
let ios = CommandLine.arguments.count > 2
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 0xff) / 255, CGFloat(hex >> 8 & 0xff) / 255, CGFloat(hex & 0xff) / 255, alpha])!
}
func gradient(_ stops: [UInt32]) -> CGGradient { CGGradient(colorsSpace: space, colors: stops.map { color($0) } as CFArray, locations: nil)! }
func round(_ rect: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil) }
// The App Store and the iPhone want no alpha.
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: (ios ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!

if !ios {
    let body = round(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.3))
    context.addPath(body); context.setFillColor(color(0x0B0B0C)); context.fillPath()
    context.restoreGState()
    context.addPath(body); context.clip()
    context.translateBy(x: 100, y: 100); context.scaleBy(x: 824 / 1024, y: 824 / 1024)
}
context.drawLinearGradient(gradient([0x1C1C20, 0x050506]), start: CGPoint(x: 0, y: 1024), end: .zero, options: [])

let sky = gradient([0x68C2FA, 0xA4DCFC, 0xFCECCC, 0xFFD670, 0xFFB154, 0xFF8A5C, 0xF5687E, 0x9A62E8])
let blocks: [(rect: CGRect, radius: CGFloat, lit: Bool)] = [
    (CGRect(x: 232, y: 664, width: 560, height: 136), 60, false),
    (CGRect(x: 232, y: 372, width: 560, height: 260), 84, true),
    (CGRect(x: 232, y: 224, width: 560, height: 116), 56, false),
]
for block in blocks {
    let path = round(block.rect, block.radius)
    if block.lit {
        context.saveGState()
        context.setShadow(offset: .zero, blur: 110, color: color(0xFFC870, 0.55))
        context.addPath(path); context.setFillColor(color(0x0A0A0B)); context.fillPath()
        context.restoreGState()
    }
    context.saveGState()
    context.addPath(path); context.clip()
    context.drawLinearGradient(sky, start: CGPoint(x: 0, y: 800), end: CGPoint(x: 0, y: 220), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}
if !ios {
    // A fine edge, so the black body does not melt into a dark Dock.
    context.addPath(round(CGRect(x: 3, y: 3, width: 1018, height: 1018), 228))
    context.setLineWidth(6); context.setStrokeColor(color(0xFFFFFF, 0.12)); context.strokePath()
}
try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
