import AppKit

enum DialScreen {
    static let paths: [[[CGFloat]]] = [
        [[5,1],[28,1],[30,3],[27,5],[6,5],[3,3]],
        [[30,5],[32,7],[32,27],[30,29],[28,27],[28,8]],
        [[30,34],[32,36],[32,56],[30,58],[28,55],[28,37]],
        [[6,58],[27,58],[30,60],[28,62],[5,62],[3,60]],
        [[2,35],[4,33],[6,36],[6,55],[4,58],[2,56]],
        [[2,7],[4,5],[6,8],[6,27],[4,30],[2,28]],
        [[6,29],[27,29],[30,31],[27,33],[6,33],[3,31]]]
    static let digits = ["abcdef", "bc", "abged", "abgcd", "fgbc", "afgcd", "afgecd", "abc", "abcdefg", "abfgcd"]
    static func width(_ text: String) -> CGFloat {
        max(0, text.reduce(CGFloat(0)) { $0 + ($1 == ":" ? 17 : 42) } - 10)
    }
    /// One drawn digit inside its cell: vertical offset in digit units (positive is down) and opacity.
    struct Glyph: Equatable { let digit: Int; let offset: CGFloat; let alpha: CGFloat }
    /// Digit cells in motion, keyed by character position in the full text; other cells draw normally.
    struct Roll: Equatable { let cells: [Int: [Glyph]] }
    static func number(_ text: String, x: CGFloat, y: CGFloat, scale: CGFloat, paused: Bool, context: CGContext, roll: Roll? = nil) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: scale, y: scale)
        var pen: CGFloat = 0
        for (position, char) in text.enumerated() {
            if char.isNumber, let glyphs = roll?.cells[position] {
                // Odometer-like swap clipped to the digit's own cell.
                context.saveGState()
                context.clip(to: CGRect(x: pen - 2, y: 0.5, width: 38, height: 62)) // the glyph's own band: nothing peeks past the baseline
                for glyph in glyphs { segments(glyph.digit, pen: pen, offset: glyph.offset, alpha: glyph.alpha, paused: paused, context: context) }
                context.restoreGState()
                pen += 42
                continue
            }
            if char == ":" {
                context.setFillColor(NSColor(white: paused ? 0.533 : 0.718, alpha: 1).cgColor)
                for y: CGFloat in [20, 41] {
                    context.addPath(CGPath(roundedRect: CGRect(x: pen + 3, y: y, width: 2.5, height: 3.3),
                                           cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
                    context.fillPath()
                }
                pen += 17
                continue
            }
            guard let digit = char.wholeNumberValue else { continue }
            segments(digit, pen: pen, offset: 0, alpha: 1, paused: paused, context: context)
            pen += 42
        }
        context.restoreGState()
    }
    static func segments(_ digit: Int, pen: CGFloat, offset: CGFloat, alpha: CGFloat, paused: Bool, context: CGContext) {
        guard alpha > 0.001 else { return }
        context.setFillColor(NSColor(white: paused ? 0.588 : 0.929, alpha: alpha).cgColor)
        for (index, points) in paths.enumerated() where digits[digit].contains(Array("abcdefg")[index]) {
            context.move(to: CGPoint(x: points[0][0] + pen, y: points[0][1] + offset))
            for point in points.dropFirst() { context.addLine(to: CGPoint(x: point[0] + pen, y: point[1] + offset)) }
            context.closePath()
            context.fillPath()
        }
    }
    static func pixels(_ text: String, paused: Bool, running: Bool, editing: NSRange?, roll: Roll? = nil) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
        pixels.withUnsafeMutableBytes { draw(text, paused: paused, running: running, editing: editing, roll: roll, into: $0) }
        // Top row first, exactly as uploaded to the display texture.
        return pixels
    }
    /// Draws the 1024² top-to-bottom texture into `bytes` (cleared first), so a rolling dial reuses one buffer per frame.
    static func draw(_ text: String, paused: Bool, running: Bool, editing: NSRange?, roll: Roll?, into bytes: UnsafeMutableRawBufferPointer) {
        precondition(bytes.count >= 1024 * 4096)
        bytes.baseAddress!.initializeMemory(as: UInt8.self, repeating: 0, count: 1024 * 4096)
        do {
            let context = CGContext(data: bytes.baseAddress, width: 1024, height: 1024, bitsPerComponent: 8,
                bytesPerRow: 4096, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.translateBy(x: 0, y: 1024)
            context.scaleBy(x: 1, y: -1)
            let parts = text.split(separator: ":").map(String.init)
            let major = parts.dropLast().joined(separator: ":"), seconds = parts.last ?? "00"
            let scale: CGFloat = major.count <= 3 ? 4.15 : major.count == 4 ? 3.35 : 2.85
            let mainWidth = width(major) * scale, smallWidth = width(":" + seconds) * 2.25
            let x = (1024 - mainWidth - 35 - smallWidth) / 2
            if let editing {
                let start = min(major.count, editing.location), end = min(major.count, editing.location + editing.length)
                let top = 657 - 62 * scale
                if start != end {
                    context.setFillColor(NSColor(white: 0.28, alpha: 1).cgColor)
                    context.fill(CGRect(x: x + CGFloat(start) * 42 * scale, y: top - 7,
                        width: CGFloat(end - start) * 42 * scale - 6, height: 62 * scale + 14))
                }
                let caret = end == major.count ? max(0, width(major)) + 4 : CGFloat(end) * 42
                context.setFillColor(NSColor.white.cgColor)
                context.fill(CGRect(x: x + caret * scale, y: top - 7, width: 3, height: 62 * scale + 14))
            }
            // Only the minutes/hours prefix ever rolls (its positions match the full text); seconds change in place.
            number(major, x: x, y: 657 - 62 * scale, scale: scale, paused: paused, context: context, roll: roll)
            number(":" + seconds, x: x + mainWidth + 35, y: 657 - 62 * 2.25, scale: 2.25, paused: paused, context: context)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 42, weight: .medium),
                .foregroundColor: NSColor(calibratedRed: 0.761, green: 0.773, blue: 0.776, alpha: 1)]
            for (label, center) in [(parts.count > 2 ? "H · MIN" : "MIN", x + mainWidth / 2),
                                     ("SEG", x + mainWidth + 35 + smallWidth / 2)] {
                let value = label as NSString
                value.draw(at: CGPoint(x: center - value.size(withAttributes: attributes).width / 2, y: 680), withAttributes: attributes)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
