import AppKit

@MainActor class SoundButton: NSButton {
    var selectionRow = false
    var selectionControl = false
    override func accessibilityValue() -> Any? { selectionControl ? NSNumber(value: state == .on) : super.accessibilityValue() }
    var multiline = false
    var symbol: String?
    var plain = false
    var dark = false
    var onArrow: ((UInt16) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        if !selectionRow && (!plain || state == .on) {
            let appearanceDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
            if dark { NSColor.labelColor.setFill(); path.fill() }
            else {
                func color(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
                NSGradient(starting: color(appearanceDark ? 48/255 : 1), ending: color(appearanceDark ? 36/255 : 240/255))?.draw(in: path, angle: 90)
                NSColor.white.withAlphaComponent(appearanceDark ? 0.08 : 0.7).setStroke(); path.lineWidth = 1; path.stroke()
            }
        }
        if isHighlighted && isEnabled && (!selectionControl || state == .on || selectionRow) {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        }
        let color: NSColor = !isEnabled ? .tertiaryLabelColor : dark ? .windowBackgroundColor : .labelColor
        if selectionRow && state == .on, let image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil) {
            let tinted = image.withSymbolConfiguration(.init(paletteColors: [color])) ?? image
            tinted.draw(in: NSRect(x: bounds.width - 22, y: bounds.midY - 6, width: 12, height: 12))
        }
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = alignment == .left ? .left : .center
        paragraph.lineBreakMode = multiline ? .byWordWrapping : .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? .systemFont(ofSize: 11), .foregroundColor: color, .paragraphStyle: paragraph]
        if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let height = 14 * image.size.height / image.size.width
            let tinted = image.withSymbolConfiguration(.init(paletteColors: [color])) ?? image
            tinted.draw(in: NSRect(x: bounds.midX - 7, y: bounds.midY - height / 2, width: 14, height: height))
        }
        let lineHeight = ceil((font ?? .systemFont(ofSize: 12)).ascender - (font ?? .systemFont(ofSize: 12)).descender)
        let height = multiline ? min(bounds.height - 4, lineHeight * 2) : title.size(withAttributes: attributes).height
        if symbol == nil {
            let rect = NSRect(x: 5, y: (bounds.height - height) / 2, width: bounds.width - (selectionRow ? 34 : 10), height: height)
            (title as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes)
        }
        if window?.firstResponder === self {
            NSColor.labelColor.withAlphaComponent(0.75).setStroke()
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
            path.lineWidth = 2; path.stroke()
        }
    }
    override func keyDown(with event: NSEvent) {
        if [123, 124, 125, 126, 115, 119].contains(event.keyCode), let onArrow { onArrow(event.keyCode) }
        else { super.keyDown(with: event) }
    }
}
@MainActor final class SoundSlider: NSSlider {
    override func draw(_ dirtyRect: NSRect) {
        SoundFocus.draw(self)
        NSColor.separatorColor.setFill(); NSRect(x: 2, y: bounds.midY - 1, width: bounds.width - 4, height: 2).fill()
        let x = 6 + (bounds.width - 12) * CGFloat((doubleValue - minValue) / max(1, maxValue - minValue))
        NSColor.labelColor.setFill(); NSBezierPath(ovalIn: NSRect(x: x - 6, y: bounds.midY - 6, width: 12, height: 12)).fill()
    }
}
