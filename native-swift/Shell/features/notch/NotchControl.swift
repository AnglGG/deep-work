import AppKit
import MotionSystem

/// The buttons of the notch, drawn here in the system's shapes and always lit. The notch's window never takes the
/// keyboard, and AppKit paints its own controls greyed in such a window: the prominent one loses its fill and the switch its
/// colour, whatever `tintProminence` or an overridden `isKeyWindow` say. SwiftUI's `appearsActive` is the one public way out
/// (macOS 27.2) and only half of one: it lights its prominent button and its checkbox, not its switch nor the plain bezel.
/// Hover, press and Reduce Motion are `ControlFeedback`'s; the focus ring is the system's, around `shape`.
class NotchControl: SpokenButton {
    /// AppKit lights and unlights the cell of a pressed button without setting `isHighlighted`: here is where it says so.
    private final class Cell: NSButtonCell {
        override func highlight(_ flag: Bool, withFrame frame: NSRect, in view: NSView) {
            super.highlight(flag, withFrame: frame, in: view); (view as? NotchControl)?.feedback.press(flag)
        }
    }
    override class var cellClass: AnyClass? { get { Cell.self } set {} }
    private(set) lazy var feedback = ControlFeedback(self)
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        isBordered = false; setButtonType(.momentaryChange); _ = feedback
    }
    /// What is filled, washed and ringed: a capsule, or a circle when it is square.
    var shape: NSBezierPath { Self.capsule(bounds) }
    static func capsule(_ rect: NSRect) -> NSBezierPath { NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }

    /// Fills `path` with the state's wash over it; with «Aumentar contraste» a fill that is not ink gets an outline.
    func paint(_ path: NSBezierPath, _ fill: NSColor?, ink: Bool = false) {
        fill?.withAlphaComponent(isEnabled ? 1 : 0.5).setFill()
        if fill != nil { path.fill() }
        feedback.fill(path, ink ? .primary : .surface)
        guard fill != nil, !ink, Theme.isHighContrast(effectiveAppearance) else { return }
        NSGraphicsContext.saveGraphicsState(); path.addClip()
        Theme.controlOutline.setStroke(); path.lineWidth = 2; path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
    /// A symbol and a caption, together in the middle of the control.
    func label(_ symbol: NSImage?, _ text: String = "", size: CGFloat, weight: NSFont.Weight = .medium, color: NSColor, dims: Bool = true) {
        let color = color.withAlphaComponent(isEnabled || !dims ? 1 : 0.4)
        let mark = symbol?.withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [color])))
        let words = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
        let wide = Self.width(symbol, text, size: size, weight: weight), tall = words.size().height
        var x = (bounds.width - wide) / 2
        if let mark {
            mark.draw(in: NSRect(x: x, y: (bounds.height - mark.size.height) / 2, width: mark.size.width, height: mark.size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += mark.size.width + Self.gap
        }
        if !text.isEmpty { words.draw(at: NSPoint(x: x, y: (bounds.height - tall) / 2)) }
    }
    static let gap: CGFloat = 6
    static func width(_ symbol: NSImage?, _ text: String, size: CGFloat, weight: NSFont.Weight = .medium) -> CGFloat {
        let mark = symbol?.withSymbolConfiguration(.init(pointSize: size, weight: weight))?.size.width ?? 0
        return mark + (mark > 0 && !text.isEmpty ? gap : 0) + (text.isEmpty ? 0 : NotchText.width(text, size: size, weight: weight))
    }
}

/// A round button with a symbol alone: «···», and a row's bin and ⇄.
final class NotchIconButton: NotchControl {
    override init(frame: NSRect) { super.init(frame: frame); title = "" }
    required init?(coder: NSCoder) { fatalError() }
    var taskID: String?
    var symbol = "" { didSet { if oldValue != symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil); needsDisplay = true } } }
    var ink = Theme.text { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) { paint(shape, Theme.control); label(image, size: 12, color: ink) }
}

/// A quiet answer in words («y N más», «Más tarde»): no fill until the pointer comes.
final class NotchTextButton: NotchControl {
    static let inset: CGFloat = 8
    var ink = Theme.text2 { didSet { needsDisplay = true } }
    var text: String { get { title } set { if title != newValue { title = newValue; needsDisplay = true } } }
    var fittingWidth: CGFloat { NotchText.width(text, size: 12) + 2 * Self.inset }
    /// Words that answer nothing («y 1 más en Deep Work») read like the others: only the wash goes.
    override func draw(_ dirtyRect: NSRect) { paint(shape, nil); label(nil, text, size: 12, color: ink, dims: false) }
}

/// A tab of the open notch: its symbol, over a capsule while it is the one shown.
final class NotchTabButton: NotchControl {
    var chosen = false { didSet { if oldValue != chosen { needsDisplay = true } } }
    override func draw(_ dirtyRect: NSRect) { paint(shape, chosen ? Theme.control : nil); label(image, size: 14, color: chosen ? Theme.text : Theme.text2) }
}
