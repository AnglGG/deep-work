import AppKit

final class CalendarStyle {
    var dark: Bool
    init(dark: Bool) { self.dark = dark }
    var foreground: NSColor { dark ? NSColor(white: 0.929, alpha: 1) : NSColor(white: 0.086, alpha: 1) }
    var background: NSColor { dark ? NSColor(white: 0.067, alpha: 1) : NSColor(white: 0.98, alpha: 1) }
    var muted: NSColor { dark ? NSColor(white: 0.541, alpha: 1) : NSColor(white: 0.420, alpha: 1) }
    var line: NSColor { NSColor(white: dark ? 0.149 : 0.902, alpha: 1) }
    var soft: NSColor { NSColor(white: dark ? 0.114 : 0.937, alpha: 1) }
    var success: NSColor { dark ? NSColor(red: 0.83, green: 0.96, blue: 0.60, alpha: 1) : NSColor(red: 0.18, green: 0.30, blue: 0.06, alpha: 1) }
    func text(_ text: String, in rect: NSRect, size: CGFloat = 12, color: NSColor? = nil, weight: NSFont.Weight = .regular, centered: Bool = false) {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = centered ? .center : .left
        (text as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color ?? foreground, .paragraphStyle: paragraph])
    }
}
final class CalendarButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    var style = CalendarStyle(dark: false), emphasized = false, plain = false, completed = false, alignLeading = false
    var handler: () -> Void = {}
    init(_ title: String, action: @escaping () -> Void) {
        super.init(frame: .zero); self.title = title; handler = action
        isBordered = false; target = self; self.action = #selector(invoke)
        focusRingType = .exterior; setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { guard isEnabled else { return }; handler() }
    override func draw(_ dirtyRect: NSRect) {
        if !plain {
            let path = NSBezierPath(roundedRect: bounds, xRadius: bounds.height/2, yRadius: bounds.height/2)
            if emphasized { style.foreground.setFill();path.fill() }
            else if completed { NSColor(red:0.83,green:0.96,blue:0.60,alpha:1).setFill(); path.fill() }
            else {
                let top = NSColor(white:style.dark ? 0.17:1,alpha:isEnabled ? 0.9:0.35)
                let bottom = NSColor(white:style.dark ? 0.12:0.95,alpha:isEnabled ? 0.9:0.35)
                NSGradient(starting:top,ending:bottom)?.draw(in:path,angle:90)
            }
        }
        style.text(title, in: NSRect(x: 5, y: (bounds.height - 16)/2, width: bounds.width-10, height: 17),
            color: completed ? NSColor(red:0.14,green:0.22,blue:0.05,alpha:1) : isEnabled ? (emphasized ? style.background : style.foreground) : style.muted, centered: !alignLeading)
        if window?.firstResponder === self {
            style.foreground.setStroke(); let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 12, yRadius: 12)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}
