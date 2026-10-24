import AppKit

final class NativeDial: NSView, NSTextFieldDelegate {
    let graphics: DialGraphics
    var changed: ((Int) -> Void)?
    var minutes = 45
    var active = false
    var paused = false
    var clockText = "45:00"
    var angle = 90.0
    var held = false
    var previousAngle = 0.0
    var dragPosition = 90.0
    var selectionObserver: NSObjectProtocol?
    var wheelRemainder = 0.0
    var progress = 0.0
    var kind = "profundo"
    var image: NSImage?
    var imageKey = ""
    let editor = NSTextField()
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { !active }
    init(graphics: DialGraphics) {
        self.graphics = graphics
        super.init(frame: .zero)
        editor.isHidden = true
        editor.delegate = self
        editor.alignment = .center
        editor.font = .monospacedDigitSystemFont(ofSize: 40, weight: .light)
        editor.textColor = .clear
        editor.drawsBackground = false
        editor.isBezeled = false
        editor.backgroundColor = SessionStyle.color(0.06)
        editor.setAccessibilityLabel("Minutos, entre 1 y 1440")
        addSubview(editor)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Duración en minutos")
        setAccessibilityMinValue(1)
        setAccessibilityMaxValue(1440)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func layout() {
        super.layout()
        editor.frame = NSRect(x: bounds.width * 0.23, y: bounds.height * 0.40, width: bounds.width * 0.54, height: 54)
    }
    override func draw(_ dirtyRect: NSRect) {
        let text = editor.isHidden ? clockText : editor.stringValue + ":00"
        let selection = (editor.currentEditor() as? NSTextView)?.selectedRange()
        let key = "\(text)|\(String(describing: selection))|\(paused)|\(active)|\(angle)|\(held)"
        if imageKey != key {
            image = graphics.image(text: text, paused: paused, running: active, angle: angle, held: held, editing: editor.isHidden ? nil : selection)
            imageKey = key
        }
        SessionBackdrop.dialShadow(bounds)
        image?.draw(in: bounds)
        drawOverlay()
        if !active, window?.firstResponder === self {
            SessionStyle.color(0.45).setStroke()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 7, dy: 7)).stroke()
        }
        setAccessibilityValue(minutes)
    }
}
