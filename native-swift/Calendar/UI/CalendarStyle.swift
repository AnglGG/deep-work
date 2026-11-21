import AppKit

final class CalendarStyle {
    var dark: Bool
    init(dark: Bool) { self.dark = dark }
    func gray(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
    var foreground: NSColor { dark ? gray(237/255) : gray(22/255) }
    var background: NSColor { dark ? gray(17/255) : gray(250/255) }
    var muted: NSColor { dark ? NSColor(srgbRed: 170/255, green: 170/255, blue: 170/255, alpha: 1) : NSColor(srgbRed: 97/255, green: 97/255, blue: 97/255, alpha: 1) }
    var line: NSColor { gray(dark ? 51/255 : 230/255) }
    var soft: NSColor { gray(dark ? 29/255 : 239/255) }
    /// The calendar list's card in Ajustes: the organizer's warm sunken grey in light (never a cool flat grey).
    var listCard: NSColor { dark ? gray(29/255) : NSColor(srgbRed: 246/255, green: 246/255, blue: 243/255, alpha: 1) }
    var popoverLine: NSColor { gray(dark ? 0.55 : 0.5) }
    var success: NSColor { dark ? NSColor(red: 0.83, green: 0.96, blue: 0.60, alpha: 1) : NSColor(red: 0.18, green: 0.30, blue: 0.06, alpha: 1) }
    func text(_ text: String, in rect: NSRect, size: CGFloat = 12, color: NSColor? = nil, weight: NSFont.Weight = .regular, centered: Bool = false, wrap: Bool = false) {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = wrap ? .byWordWrapping : .byTruncatingTail
        paragraph.alignment = centered ? .center : .left
        (text as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color ?? foreground, .paragraphStyle: paragraph])
    }
}
final class CalendarButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    var style = CalendarStyle(dark: false), emphasized = false, plain = false, completed = false, alignLeading = false, wrapsTitle = false
    var handler: () -> Void = {}
    init(_ title: String, action: @escaping () -> Void) {
        super.init(frame: .zero); self.title = title; handler = action
        isBordered = false; target = self; self.action = #selector(invoke)
        focusRingType = .none; setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { guard isEnabled else { return }; handler() }
    func wrappedHeight(width: CGFloat) -> CGFloat {
        let height = (title as NSString).boundingRect(with: NSSize(width: max(1, width-20), height: 1000), options: .usesLineFragmentOrigin,
            attributes: [.font: NSFont.systemFont(ofSize: 12)]).height
        return max(34, min(51, ceil(height))+14)
    }
    override func draw(_ dirtyRect: NSRect) {
        if !plain {
            let radius = wrapsTitle ? 8 : bounds.height/2
            let path = NSBezierPath(continuousRect: bounds, radius: radius)
            if emphasized { style.foreground.setFill();path.fill() }
            else if completed { NSColor(red:0.83,green:0.96,blue:0.60,alpha:1).setFill(); path.fill() }
            else if !style.dark {
                // Light: a flat warm control with a faint ring, as the organizer's (no white gradient).
                NSColor(srgbRed:252/255,green:252/255,blue:250/255,alpha:isEnabled ? 1:0.5).setFill(); path.fill()
                style.line.setStroke(); let ring = NSBezierPath(continuousRect: bounds.insetBy(dx:0.5,dy:0.5), radius: max(0, radius-0.5)); ring.lineWidth = 1; ring.stroke()
            }
            else {
                let top = NSColor(white:style.dark ? 0.17:1,alpha:isEnabled ? 0.9:0.35)
                let bottom = NSColor(white:style.dark ? 0.12:0.95,alpha:isEnabled ? 0.9:0.35)
                NSGradient(starting:top,ending:bottom)?.draw(in:path,angle:90)
            }
        }
        if isHighlighted && isEnabled {
            style.foreground.withAlphaComponent(0.10).setFill()
            NSBezierPath(continuousRect: bounds, radius: bounds.height / 2).fill()
        }
        let color = completed ? NSColor(red:0.14,green:0.22,blue:0.05,alpha:1) : isEnabled ? (emphasized ? style.background : style.foreground) : style.muted
        if wrapsTitle {
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byWordWrapping
            (title as NSString).draw(with: bounds.insetBy(dx: 10, dy: 7), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: color, .paragraphStyle: paragraph])
        } else {
            style.text(title, in: NSRect(x: 5, y: (bounds.height - 16)/2, width: bounds.width-10, height: 17), color: color, centered: !alignLeading)
        }
        if window?.firstResponder === self {
            color.setStroke(); let radius: CGFloat = wrapsTitle ? 6 : 12
            let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 2, dy: 2), radius: radius)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}
