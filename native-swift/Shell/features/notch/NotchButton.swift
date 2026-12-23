import AppKit

final class NotchButton: NSButton {
    var prominent = false
    /// «Terminar»: green, so ending a session is never mistaken for pausing it.
    var accent: NSColor?
    var caption = "" { didSet { if oldValue != caption { configure() } } }
    /// The tabbed notch's compact form: a pill with the icon and the caption inline. A prominent pill («Pausar»,
    /// «Seguir») is the same muted pill a step stronger, never a white block on the black notch.
    var pill = false { didSet { if oldValue != pill { configure() } } }
    /// Bloque's «Pausar»/«Reanudar»: the one white pill of the notch, black ink.
    var filled = false { didSet { if oldValue != filled { configure() } } }
    /// Caption size of a pill (13 in Bloque's 32 pt row).
    var fontSize: CGFloat = 12 { didSet { if oldValue != fontSize { configure() } } }
    /// «Descartar»: only for a block started by mistake, so a quiet text button (an ✕ and the word in the error colour,
    /// no fill) set apart from the answers, which read first; a faint error wash only while pressed.
    var destructive = false { didSet { if oldValue != destructive { configure() } } }
    override var image: NSImage? { didSet { if pill, image !== oldValue { imagePosition = .imageLeading } } }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    /// «↶ Deshacer»: the one undo control of the notch (Tareas' deleted task, the wings' «Bloque descartado»), a muted
    /// pill a step stronger, like «Pausar».
    static func undo(label: String, tip: String) -> NotchButton {
        let button = NotchButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Deshacer")!, target: nil, action: nil)
        button.compact = true; button.caption = "Deshacer"; button.pill = true; button.prominent = true; button.isBordered = false
        button.setAccessibilityLabel(label); button.setAccessibilityRole(.button); button.toolTip = tip
        return button
    }
    /// A pill is the system's capsule button; the wings' round one (no tabs) keeps its own drawing.
    private func configure() {
        guard pill else { needsDisplay = true; return }
        title = caption; isBordered = !filled; controlSize = compact ? .regular : .large; imagePosition = .imageLeading; imageHugsTitle = true; contentTintColor = nil
        font = .systemFont(ofSize: fontSize, weight: .semibold); symbolConfiguration = .init(pointSize: fontSize - 1, weight: .semibold)
        if destructive { bezelStyle = .accessoryBarAction; showsBorderOnlyWhileMouseInside = true; contentTintColor = .systemRed; font = .systemFont(ofSize: 12, weight: .medium) }
        // The notch never takes the keyboard, and the system greys a prominent button in such a window: the one white pill is drawn.
        else if filled { contentTintColor = .black } else { bezelStyle = .push; borderShape = .capsule }
        invalidateIntrinsicContentSize()
    }
    /// In the wings, level with the camera.
    var compact = false { didSet { if oldValue != compact { configure() } } }
    var pillWidth: CGFloat { ceil(intrinsicContentSize.width) + (filled ? 24 : 0) }
    override func draw(_ dirtyRect: NSRect) {
        if pill {
            if filled {
                NSColor.white.withAlphaComponent(isHighlighted ? 0.64 : 0.92).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
            }
            super.draw(dirtyRect); return
        }
        let circle = NSRect(x: (bounds.width - 32) / 2, y: 0, width: 32, height: 32)
        (accent ?? (prominent ? NSColor.white : NSColor(calibratedWhite: 0.14, alpha: 1))).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let tint: NSColor = prominent ? .black : .white
        let symbol = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
        symbol?.draw(in: circle.insetBy(dx: 9, dy: 9), from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.4,
                     respectFlipped: true, hints: nil)
        let style = NSMutableParagraphStyle(); style.alignment = .center
        (caption as NSString).draw(in: NSRect(x: 0, y: 35, width: bounds.width, height: 14), withAttributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: accent == nil ? .regular : .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(accent == nil ? 0.7 : 1), .paragraphStyle: style])
        if NotchKeyboard.showsFocus(self) { NSColor.white.setStroke(); NSBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2)).stroke() }
    }
}
