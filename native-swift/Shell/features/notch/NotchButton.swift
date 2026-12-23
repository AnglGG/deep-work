import AppKit
import MotionSystem

final class NotchButton: NotchControl {
    var prominent = false
    /// «Terminar»: green, so ending a session is never mistaken for pausing it.
    var accent: NSColor?
    var caption = "" { didSet { if oldValue != caption { title = caption; needsDisplay = true } } }
    /// The tabbed notch's compact form: a capsule with the icon and the caption inline.
    var pill = false { didSet { if oldValue != pill { needsDisplay = true } } }
    /// Bloque's «Pausar»/«Reanudar»: the one white pill of the notch, black ink.
    var filled = false { didSet { if oldValue != filled { needsDisplay = true } } }
    /// Caption size of a pill (13 in Bloque's 32 pt row).
    var fontSize: CGFloat = 12 { didSet { if oldValue != fontSize { needsDisplay = true } } }
    override var image: NSImage? { didSet { needsDisplay = true } }
    /// «↶ Deshacer»: the one undo control of the notch (Tareas' deleted task, the wings' «Bloque descartado»).
    static func undo(label: String, tip: String) -> NotchButton {
        let button = NotchButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Deshacer")!, target: nil, action: nil)
        button.caption = "Deshacer"; button.pill = true; button.prominent = true
        button.setAccessibilityLabel(label); button.setAccessibilityRole(.button); button.toolTip = tip
        return button
    }
    var pillWidth: CGFloat { ceil(Self.width(image, caption, size: fontSize)) + 2 * (fontSize > 12 ? 14 : 11) }
    override func draw(_ dirtyRect: NSRect) {
        if pill {
            paint(shape, filled ? Theme.primary : Theme.control, ink: filled)
            label(image, caption, size: fontSize, color: filled ? Theme.onPrimary : Theme.text)
            return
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
    }
}
