import AppKit
import MotionSystem

final class CalendarStyle {
    var dark = false
    func gray(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
    var foreground: NSColor { dark ? gray(237/255) : gray(22/255) }
    var background: NSColor { dark ? gray(17/255) : gray(250/255) }
    var muted: NSColor { dark ? NSColor(srgbRed: 170/255, green: 170/255, blue: 170/255, alpha: 1) : NSColor(srgbRed: 97/255, green: 97/255, blue: 97/255, alpha: 1) }
    var line: NSColor { gray(dark ? 51/255 : 230/255) }
    /// The calendar list's card in Ajustes: the organizer's warm sunken grey in light (never a cool flat grey).
    var listCard: NSColor { dark ? gray(29/255) : NSColor(srgbRed: 246/255, green: 246/255, blue: 243/255, alpha: 1) }
    func text(_ text: String, in rect: NSRect, size: CGFloat = 12, color: NSColor? = nil, weight: NSFont.Weight = .regular, centered: Bool = false, wrap: Bool = false) {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = wrap ? .byWordWrapping : .byTruncatingTail
        paragraph.alignment = centered ? .center : .left
        (text as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color ?? foreground, .paragraphStyle: paragraph])
    }
}
/// Ajustes › Calendarios: the system's button with a closure; `emphasized` is the panel's one action, on ↵.
final class CalendarButton: SpokenButton {
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    var emphasized = false { didSet { tint(); keyEquivalent = emphasized ? "\r" : "" } }
    override var isEnabled: Bool { didSet { tint() } }
    /// White as every other main button (`SystemButton.prominent`), grey while it cannot be pressed.
    private func tint() { let on = emphasized && isEnabled; bezelColor = on ? Theme.text : nil; tintProminence = on ? .primary : emphasized ? .none : .automatic }
    var handler: () -> Void = {}
    init(_ title: String, action: @escaping () -> Void) {
        super.init(frame: .zero); self.title = title; handler = action
        bezelStyle = .push; controlSize = .large; font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
        target = self; self.action = #selector(invoke); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { guard isEnabled else { return }; handler() }
}
