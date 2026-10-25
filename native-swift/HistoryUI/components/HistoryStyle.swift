import AppKit

enum HistoryStyle {
    static func color(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
    static func foreground(_ dark: Bool) -> NSColor { color(dark ? 0.929 : 0.086) }
    static func muted(_ dark: Bool) -> NSColor { color(dark ? 0.667 : 0.380) }
    static func background(_ dark: Bool) -> NSColor { color(dark ? 0.067 : 0.980) }
    static func label(_ text: String, size: CGFloat = 11, dark: Bool, muted: Bool = true) -> NSTextField {
        let field = HistoryText(labelWithString: text)
        field.font = .systemFont(ofSize: size)
        field.textColor = muted ? Self.muted(dark) : foreground(dark)
        field.lineBreakMode = .byTruncatingTail
        return field
    }
    static func duration(_ ms: Double) -> String {
        if ms <= 0 { return "0 min" }
        if ms < 1000 { return "menos de 1 s" }
        if ms < 60000 { return "\(Int((ms / 1000).rounded())) s" }
        let minutes = Int(ms / 60000)
        return minutes >= 60 ? "\(minutes / 60) h" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "") : "\(minutes) min"
    }
    static func goal(_ minutes: Int) -> String {
        "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60)")
    }
    static func breakdown(deep: Double, shallow: Double) -> String {
        "Profundo \(duration(deep)) · Superficial \(duration(shallow))"
    }
}
class HistoryButton: NSButton {
    var invoke: () -> Void
    var dark = false
    var selected = false
    var secondary = false
    init(_ title: String, id: String, action: @escaping () -> Void) {
        invoke = action
        super.init(frame: .zero)
        self.title = title; identifier = NSUserInterfaceItemIdentifier(id)
        target = self; self.action = #selector(fire)
        isBordered = false; bezelStyle = .inline; font = .systemFont(ofSize: 11)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        let color = secondary ? HistoryStyle.muted(dark) : HistoryStyle.foreground(dark)
        if selected {
            HistoryStyle.background(dark).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        if isHighlighted && isEnabled {
            HistoryStyle.foreground(dark).withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let style = NSMutableParagraphStyle(); style.alignment = alignment
        (title as NSString).draw(in: NSRect(x: 3, y: (bounds.height - 15) / 2, width: bounds.width - 6, height: 16),
            withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: color, .paragraphStyle: style])
        if window?.firstResponder === self {
            color.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4).stroke()
        }
    }
    @objc func fire() { invoke() }
}
final class HistoryCanvas: NSView {
    override var isFlipped: Bool { true }
}

final class HistoryPeriodTrack: NSView {
    var dark = false
    override func draw(_ dirtyRect: NSRect) {
        HistoryStyle.color(dark ? 0.114 : 0.937).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}

final class HistoryText: NSTextField {
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        super.draw(dirtyRect)
    }
}
