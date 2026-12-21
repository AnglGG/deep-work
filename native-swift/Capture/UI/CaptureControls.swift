import AppKit

/// A capsule that opens a menu: an icon (a project's logo or a priority flag), a title and «▾».
final class CaptureChipButton: NSView {
    static let height: CGFloat = 34
    static let iconSize: CGFloat = 22
    var icon: NSImage? { didSet { needsDisplay = true } }
    var iconSize: CGFloat = CaptureChipButton.iconSize { didSet { needsDisplay = true } }
    var title = "" { didSet { setAccessibilityValue(title); needsDisplay = true } }
    var style = CaptureStyle(dark: false) { didSet { needsDisplay = true } }
    var press: () -> Void = {}

    init(label: String) {
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// A logo sits close to the edge; a small icon (the flag) gets the text padding.
    private var leading: CGFloat { icon == nil ? 12 : iconSize < CaptureChipButton.iconSize ? 12 : 6 }
    private var textX: CGFloat { icon == nil ? leading : leading + iconSize + 7 }
    var width: CGFloat { textX + CaptureStyle.width(title, CaptureStyle.controlFont) + 6 + 8 + 12 }

    override func accessibilityPerformPress() -> Bool { press(); return true }
    override func mouseDown(with event: NSEvent) { press() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func draw(_ dirtyRect: NSRect) {
        style.soft.setFill(); NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        if let icon {
            icon.draw(in: NSRect(x: leading, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize), from: .zero,
                      operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let x = textX, titleWidth = min(CaptureStyle.width(title, CaptureStyle.controlFont) + 2, bounds.width - x - 24)
        style.draw(title, in: NSRect(x: x, y: (bounds.height - 17) / 2, width: titleWidth, height: 17), font: CaptureStyle.controlFont, color: style.foreground)
        style.draw("▾", in: NSRect(x: min(x + titleWidth + 6, bounds.width - 20), y: (bounds.height - 14) / 2, width: 10, height: 14),
                   font: CaptureStyle.detailFont, color: style.faint)
    }
}

/// «Guardar ↵» in the accent; drawn quiet while there is nothing to save.
final class CaptureSaveButton: NSView {
    static let height: CGFloat = 34
    static let title = "Guardar ↵"
    var enabled = true { didSet { setAccessibilityEnabled(enabled); needsDisplay = true } }
    var style = CaptureStyle(dark: false) { didSet { needsDisplay = true } }
    var press: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Guardar")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    var width: CGFloat { CaptureStyle.width(Self.title, CaptureStyle.buttonFont) + 32 }

    override func accessibilityPerformPress() -> Bool { guard enabled else { return false }; press(); return true }
    override func mouseDown(with event: NSEvent) { if enabled { press() } }
    override func resetCursorRects() { if enabled { addCursorRect(bounds, cursor: .pointingHand) } }

    override func draw(_ dirtyRect: NSRect) {
        (enabled ? style.accent : style.soft).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        style.draw(Self.title, in: NSRect(x: 0, y: (bounds.height - 17) / 2, width: bounds.width, height: 17), font: CaptureStyle.buttonFont,
                   color: enabled ? style.onAccent : style.faint, alignment: .center)
    }
}
