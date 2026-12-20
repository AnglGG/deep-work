import AppKit

final class NotchButton: NSButton {
    var prominent = false
    /// «Terminar»: green, so ending a session is never mistaken for pausing it.
    var accent: NSColor?
    var caption = "" { didSet { if oldValue != caption { needsDisplay = true } } }
    /// The tabbed notch's compact form: a pill with the icon and the caption inline. A prominent pill («Pausar»,
    /// «Seguir») is the same muted pill a step stronger, never a white block on the black notch.
    var pill = false
    /// Bloque's «Pausar»/«Reanudar»: the one white pill of the notch, black ink.
    var filled = false
    /// Caption size of a pill (13 in Bloque's 32 pt row).
    var fontSize: CGFloat = 12 { didSet { if oldValue != fontSize { needsDisplay = true } } }
    /// «Descartar»: only for a block started by mistake, so a quiet text button (an ✕ and the word in the error colour,
    /// no fill) set apart from the answers, which read first; a faint error wash only while pressed.
    var destructive = false
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    /// «↶ Deshacer»: the one undo control of the notch (Tareas' deleted task, the wings' «Bloque descartado»), a muted
    /// pill a step stronger, like «Pausar».
    static func undo(label: String, tip: String) -> NotchButton {
        let button = NotchButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Deshacer")!, target: nil, action: nil)
        button.caption = "Deshacer"; button.pill = true; button.prominent = true; button.isBordered = false
        button.setAccessibilityLabel(label); button.setAccessibilityRole(.button); button.toolTip = tip
        return button
    }
    static let pillFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let quietFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    var pillWidth: CGFloat {
        destructive ? ceil((caption as NSString).size(withAttributes: [.font: Self.quietFont]).width) + 10 + 5 + 2 * 8
            : ceil((caption as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .semibold)]).width) + 12 + 6 + 2 * 12
    }
    override func draw(_ dirtyRect: NSRect) {
        if pill { drawPill(); return }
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
    private func drawPill() {
        if destructive { drawQuiet(); return }
        let shape = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        // Disabled: no pill, only a grey label, in the same box (nothing moves).
        let (fill, fillAlpha, ink): (NSColor, CGFloat, NSColor) =
            !isEnabled ? (Theme.white, 0, Theme.white.withAlphaComponent(0.49))
            : filled ? (Theme.white, 0.92, .black) : prominent ? (Theme.white, 0.22, Theme.white) : (Theme.white, 0.12, Theme.white)
        let alpha: CGFloat = isHighlighted ? 0.7 : 1
        fill.withAlphaComponent(fillAlpha * alpha).setFill(); shape.fill()
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let textWidth = ceil((caption as NSString).size(withAttributes: [.font: font]).width)
        let left = max(12, (bounds.width - 12 - 6 - textWidth) / 2)
        let icon = NSRect(x: left, y: (bounds.height - 12) / 2, width: 12, height: 12)
        image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [ink])))?
            .draw(in: icon, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
        (caption as NSString).draw(at: NSPoint(x: icon.maxX + 6, y: (bounds.height - (font.ascender - font.descender)) / 2), withAttributes: [
            .font: font, .foregroundColor: ink.withAlphaComponent(ink.alphaComponent * alpha)])
        if NotchKeyboard.showsFocus(self) {
            ink.setStroke(); let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2 - 1, yRadius: bounds.height / 2 - 1)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
    private func drawQuiet() {
        let alpha: CGFloat = isEnabled ? 1 : 0.4
        if isHighlighted {
            Theme.error.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        }
        let icon = NSRect(x: 8, y: (bounds.height - 10) / 2, width: 10, height: 10)
        image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold).applying(.init(paletteColors: [Theme.error])))?
            .draw(in: icon, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
        (caption as NSString).draw(at: NSPoint(x: icon.maxX + 5, y: (bounds.height - 15) / 2), withAttributes: [
            .font: Self.quietFont, .foregroundColor: Theme.error.withAlphaComponent(alpha)])
        if NotchKeyboard.showsFocus(self) {
            Theme.error.setStroke(); let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2 - 1, yRadius: bounds.height / 2 - 1)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}
