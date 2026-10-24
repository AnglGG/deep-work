import AppKit

extension NativeDial {
    func drawOverlay() {
        if active {
            let radius = bounds.width * 0.3085
            let center = NSPoint(x: bounds.midX, y: bounds.midY)
            let context = NSGraphicsContext.current!.cgContext
            context.setStrokeColor(NSColor(calibratedRed: 0.294, green: 0.306, blue: 0.310, alpha: 0.5).cgColor)
            context.setLineWidth(0.53)
            context.addEllipse(in: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.strokePath()
            context.setStrokeColor(NSColor(white: 0.87, alpha: paused ? 0.26 : 0.75).cgColor)
            context.setLineWidth(1)
            context.addArc(center: center, radius: radius, startAngle: -.pi / 2,
                           endAngle: -.pi / 2 + progress * .pi * 2, clockwise: false)
            context.strokePath()
        }
        let label = active ? (paused ? "en pausa" : "quedan") + " · " + kind : ""
        SessionStyle.text(label, in: NSRect(x: 0, y: bounds.height * 0.763,
            width: bounds.width, height: 14), size: 11, color: SessionStyle.color(0.667), centered: true)
    }
}
