import AppKit
let output = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor(calibratedWhite: 0.10, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 205, yRadius: 205).fill()
let circle = NSBezierPath(ovalIn: NSRect(x: 282, y: 282, width: 460, height: 460))
NSColor(calibratedWhite: 0.96, alpha: 1).setStroke()
circle.lineWidth = 30
circle.stroke()
NSGraphicsContext.saveGraphicsState()
circle.addClip()
let half = NSBezierPath()
half.move(to: NSPoint(x: 200, y: 300))
half.line(to: NSPoint(x: 720, y: 820))
half.line(to: NSPoint(x: 900, y: 200))
half.close()
NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
half.fill()
NSGraphicsContext.restoreGraphicsState()
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
