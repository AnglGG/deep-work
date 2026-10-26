import AppKit

final class NativeDial: NSView, NSTextFieldDelegate {
    let graphics: DialGraphics
    var changed: ((Int) -> Void)?
    var invalidDuration: (() -> Void)?
    var feedback: (NSHapticFeedbackManager.FeedbackPattern) -> Void = { pattern in
        if NSApp.isActive { NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now) }
    }
    var minutes = 45
    var active = false
    var stopwatch = false
    var prepared = false
    var hours = 0
    var motion: Timer?
    var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var lastWheel = -Double.infinity
    var adjustmentTimer: Timer?
    var adjusting = false
    var paused = false
    var clockText = "45:00"
    var angle = 90.0
    var held = false
    var keyboardFocusVisible = false
    var previousAngle = 0.0
    var dragPosition = 90.0
    var changingEditorFocus = false
    var selectionObserver: NSObjectProtocol?
    var wheelRemainder = 0.0
    var progress = 0.0
    var kind = "profundo"
    var image: NSImage?
    var imageKey = ""
    var renderingError: Error?
    let editor = NSTextField()
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { !active && !stopwatch && !prepared }
    init(graphics: DialGraphics) {
        self.graphics = graphics
        super.init(frame: .zero)
        editor.cell = DialEditorCell(textCell: "")
        editor.isEditable = true; editor.isSelectable = true
        editor.isHidden = true
        editor.delegate = self
        editor.alignment = .center
        editor.font = .monospacedDigitSystemFont(ofSize: 40, weight: .light)
        editor.textColor = .clear
        editor.drawsBackground = false
        editor.isBezeled = false
        editor.focusRingType = .none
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
    override func draw(_ dirtyRect: NSRect) {
        let text = editor.isHidden ? clockText : editor.stringValue + ":00"
        let selection = (editor.currentEditor() as? NSTextView)?.selectedRange()
        let desiredPixels = bounds.width * (window?.backingScaleFactor ?? 2)
        let pixels = desiredPixels <= 600 ? 600 : Int(ceil(desiredPixels / 64)) * 64
        let key = "\(pixels)|\(text)|\(String(describing: selection))|\(paused)|\(active)|\(angle)|\(held)"
        if imageKey != key {
            do {
                image = try graphics.image(text: text, paused: paused, running: active, angle: angle, held: held, editing: editor.isHidden ? nil : selection, pixelSize: pixels)
                renderingError = nil
            }
            catch { renderingError = error; image = nil }
            imageKey = key
        }
        SessionBackdrop.dialShadow(bounds)
        image?.draw(in: bounds)
        if renderingError != nil {
            SessionStyle.text("No se ha podido dibujar el reloj", in: bounds.insetBy(dx: 15, dy: bounds.height / 2 - 12),
                size: 11, color: .secondaryLabelColor, centered: true)
        }
        drawOverlay()
        if !active, keyboardFocusVisible, window?.firstResponder === self {
            SessionStyle.color(0.45).setStroke()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 7, dy: 7)).stroke()
        }
        setAccessibilityValue(minutes)
    }
    override func becomeFirstResponder() -> Bool {
        keyboardFocusVisible = true; needsDisplay = true
        return true
    }
    override func resignFirstResponder() -> Bool {
        keyboardFocusVisible = false; needsDisplay = true
        return true
    }
}
