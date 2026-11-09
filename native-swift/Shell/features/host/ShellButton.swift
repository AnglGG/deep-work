import AppKit

final class ShellButton: NSButton {
    var invoke: () -> Void
    var selected = false
    var capsule = false
    var dark = false
    var music = false
    /// The toast's action: underlined white text, no capsule.
    var plain = false
    /// Navigation buttons leave the selected capsule to ShellSelection so it can travel between them.
    var drawsSelection = true
    init(_ title: String, invoke: @escaping () -> Void) {
        self.invoke = invoke
        super.init(frame: .zero)
        self.title = title; target = self; action = #selector(clicked)
        isBordered = false; focusRingType = .none; setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    @objc func clicked() { invoke() }
    override func draw(_ dirtyRect: NSRect) {
        if plain {
            let p = NSMutableParagraphStyle(); p.alignment = .center
            let text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.white, .underlineStyle: NSUnderlineStyle.single.rawValue, .paragraphStyle: p])
            text.draw(in: NSRect(x: 0, y: (bounds.height - 15) / 2, width: bounds.width, height: 16))
            return
        }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if (selected && drawsSelection) || capsule {
            NSGradient(starting: ShellStyle.gray(dark ? 0.188 : 1), ending: ShellStyle.gray(dark ? 0.141 : 0.94))!.draw(in: path, angle: 90)
        }
        if music {
            ShellStyle.gray(dark ? 0.25 : 0.85).setStroke()
            let divider = NSBezierPath(); divider.move(to: NSPoint(x: bounds.width - 34, y: 1))
            divider.line(to: NSPoint(x: bounds.width - 34, y: bounds.height - 1)); divider.stroke()
        }
        if isHighlighted && isEnabled {
            ShellStyle.gray(dark ? 1 : 0).withAlphaComponent(0.10).setFill(); path.fill()
        }
        ShellStyle.text(title, rect: NSRect(x: 0, y: (bounds.height - 14) / 2, width: bounds.width, height: 16),
            size: 11, color: ShellStyle.gray((selected || music) ? (dark ? 0.929 : 0.086) : (dark ? 0.667 : 0.38)), centered: true)
        if window?.firstResponder === self { ShellStyle.gray(dark ? 0.8 : 0.25).setStroke(); path.stroke() }
    }
}
enum ShellStyle {
    static func gray(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
    static func text(_ string: String, rect: NSRect, size: CGFloat, color: NSColor, centered: Bool = false) {
        let p = NSMutableParagraphStyle(); p.alignment = centered ? .center : .left; p.lineBreakMode = .byTruncatingTail
        (string as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: p])
    }
}
