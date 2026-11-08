import AppKit

/// One compact row: title on the left, origin or detail on the right, «⏎» when selected.
final class CaptureRowView: NSView {
    static let height: CGFloat = 34
    var line: CaptureLine { didSet { updateAccessibility(); needsDisplay = true } }
    var selected = false { didSet { setAccessibilitySelected(selected); needsDisplay = true } }
    var style = CaptureStyle(dark: false) { didSet { needsDisplay = true } }
    let press: () -> Void

    init(line: CaptureLine, press: @escaping () -> Void) {
        self.line = line; self.press = press
        super.init(frame: .zero)
        updateAccessibility()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private func updateAccessibility() {
        setAccessibilityElement(true)
        setAccessibilityRole(line.selectable ? .button : .staticText)
        setAccessibilityLabel(line.detail.isEmpty ? line.title : "\(line.title), \(line.detail)")
    }

    override func accessibilityPerformPress() -> Bool { guard line.selectable else { return false }; press(); return true }
    override func mouseDown(with event: NSEvent) { if line.selectable { press() } }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 6, dy: 1)
        if selected {
            let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
            style.soft.setFill(); path.fill()
            style.selection.setStroke(); path.lineWidth = 1; path.stroke()
        }
        let hint = selected && line.selectable ? "⏎" : ""
        let hintWidth: CGFloat = hint.isEmpty ? 0 : 22
        let detailWidth = min(CaptureStyle.width(line.detail, CaptureStyle.detailFont), box.width * 0.42)
        let textY = box.midY - 8.5
        let titleRect = NSRect(x: box.minX + 12, y: textY, width: box.width - 24 - detailWidth - hintWidth - (detailWidth > 0 ? 12 : 0), height: 17)
        style.draw(line.title, in: titleRect, font: CaptureStyle.rowFont, color: line.selectable ? style.foreground : style.muted)
        if detailWidth > 0 {
            style.draw(line.detail, in: NSRect(x: box.maxX - 12 - hintWidth - detailWidth, y: textY + 1.5, width: detailWidth, height: 16),
                       font: CaptureStyle.detailFont, color: style.muted, alignment: .right)
        }
        if !hint.isEmpty {
            style.draw(hint, in: NSRect(x: box.maxX - 12 - 16, y: textY, width: 16, height: 17), font: CaptureStyle.rowFont, color: style.muted, alignment: .right)
        }
    }
}

/// What the parser recognised, as text chips on one line.
final class CaptureChipsView: NSView {
    static let height: CGFloat = 36
    var chips: [String] = [] { didSet { setAccessibilityLabel("Detectado: " + chips.joined(separator: ", ")); needsDisplay = true } }
    var style = CaptureStyle(dark: false) { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Chip frames that fit; the last ones are dropped rather than overlapping (they stay in the VoiceOver label).
    var chipFrames: [NSRect] {
        var x: CGFloat = 16, frames: [NSRect] = []
        for chip in chips {
            let width = CaptureStyle.width(chip, CaptureStyle.chipFont) + 18
            if x + width > bounds.width - 16 { break }
            frames.append(NSRect(x: x, y: 6, width: width, height: 24)); x += width + 6
        }
        return frames
    }

    override func draw(_ dirtyRect: NSRect) {
        for (chip, frame) in zip(chips, chipFrames) {
            style.soft.setFill(); NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6).fill()
            style.draw(chip, in: frame.insetBy(dx: 9, dy: 4), font: CaptureStyle.chipFont, color: style.foreground)
        }
    }
}

final class CaptureLabel: NSView {
    var text: String { didSet { setAccessibilityLabel(text); needsDisplay = true } }
    var style = CaptureStyle(dark: false) { didSet { needsDisplay = true } }
    let font: NSFont
    init(_ text: String, font: NSFont) {
        self.text = text; self.font = font; super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(text)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        style.draw(text, in: bounds.insetBy(dx: 0, dy: max(0, (bounds.height - font.pointSize - 4) / 2)), font: font, color: style.muted)
    }
}
