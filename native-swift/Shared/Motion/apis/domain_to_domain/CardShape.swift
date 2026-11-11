import AppKit

/// Apple-style cards (Ángel, 11/11/2026): continuous corners (the squircle of macOS and iOS, not a circular arc)
/// and a 1 px border in a deeper shade of the card's own fill, so the outline reads as part of the card.
public extension NSBezierPath {
    /// A rounded rect with continuous corners (Figma's corner smoothing; 0.6 is close to Apple's).
    convenience init(continuousRect rect: NSRect, radius: CGFloat, smoothing: CGFloat = 0.6) {
        self.init()
        let w = rect.width, h = rect.height
        guard w > 0, h > 0 else { return }
        let limit = min(w, h) / 2, r = max(0, min(radius, limit))
        guard r > 0 else { appendRect(rect); return }
        let p = min((1 + smoothing) * r, limit), xi = min(smoothing, p / r - 1)
        let alpha = CGFloat.pi / 4 * xi, beta = CGFloat.pi / 2 * (1 - xi)
        let arc = sin(beta / 2) * r * 2.squareRoot()
        let c = r * tan((CGFloat.pi / 2 - beta) / 4) * cos(alpha), d = c * tan(alpha)
        let b = (p - arc - c - d) / 3, a = 2 * b
        let k = 4 / 3 * tan(beta / 4) * r
        // The arc's tangents: (c, d) and (d, c) normalised, written by angle so a capsule (alpha 0, c = d = 0) stays round.
        let t1 = (cos(alpha), sin(alpha)), t2 = (sin(alpha), cos(alpha))
        // Each corner in a local frame: x along the incoming edge, y along the outgoing one, origin at the vertex.
        let corners: [(NSPoint, (CGFloat, CGFloat), (CGFloat, CGFloat))] = [
            (NSPoint(x: rect.maxX, y: rect.maxY), (1, 0), (0, -1)), (NSPoint(x: rect.maxX, y: rect.minY), (0, -1), (-1, 0)),
            (NSPoint(x: rect.minX, y: rect.minY), (-1, 0), (0, 1)), (NSPoint(x: rect.minX, y: rect.maxY), (0, 1), (1, 0)),
        ]
        for (index, corner) in corners.enumerated() {
            let (k0, u, v) = corner
            func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: k0.x + x * u.0 + y * v.0, y: k0.y + x * u.1 + y * v.1) }
            let start = at(-p, 0), e1 = (-p + a + b + c, d), e2 = (e1.0 + arc, e1.1 + arc)
            if index == 0 { move(to: start) } else { line(to: start) }
            curve(to: at(e1.0, e1.1), controlPoint1: at(-p + a, 0), controlPoint2: at(-p + a + b, 0))
            curve(to: at(e2.0, e2.1), controlPoint1: at(e1.0 + k * t1.0, e1.1 + k * t1.1), controlPoint2: at(e2.0 - k * t2.0, e2.1 - k * t2.1))
            curve(to: at(0, p), controlPoint1: at(e2.0 + d, e2.1 + c), controlPoint2: at(e2.0 + d, e2.1 + b + c))
        }
        close()
    }
}

public extension Theme {
    /// The border of a card filled with `fill`: the same hue, deeper in light and lighter in dark.
    static func cardBorder(_ fill: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            var resolved = fill
            appearance.performAsCurrentDrawingAppearance { resolved = fill.usingColorSpace(.sRGB) ?? fill }
            return isDark(appearance) ? resolved.blended(withFraction: 0.14, of: .white) ?? resolved
                                      : resolved.blended(withFraction: 0.10, of: .black) ?? resolved
        }
    }
    /// Fills a card with continuous corners and strokes its 1 px border inside the bounds.
    static func drawCard(_ rect: NSRect, radius: CGFloat, fill: NSColor, border: NSColor? = nil) {
        fill.setFill(); NSBezierPath(continuousRect: rect, radius: radius).fill()
        let line = NSBezierPath(continuousRect: rect.insetBy(dx: 0.5, dy: 0.5), radius: max(0, radius - 0.5))
        line.lineWidth = 1; (border ?? cardBorder(fill)).setStroke(); line.stroke()
    }
}
