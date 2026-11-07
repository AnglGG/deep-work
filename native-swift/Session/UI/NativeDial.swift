import AppKit

final class NativeDial: NSView, NSTextFieldDelegate, MotionUncapturable {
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
    /// Live system preference through the shared motion policy; checks may override it.
    var reduceMotionOverride: Bool?
    var reduceMotion: Bool {
        get { reduceMotionOverride ?? Motion.reduced }
        set { reduceMotionOverride = newValue }
    }
    var lastWheel = -Double.infinity
    var adjustmentTimer: Timer?
    var adjusting = false
    var paused = false
    var clockText = "45:00" {
        didSet {
            if clockText != oldValue { beginRoll(from: oldValue, modeChanged: textStopwatch != stopwatch) }
            textStopwatch = stopwatch
        }
    }
    /// Digit roll in progress after a discrete preparation change; nil when the text is settled.
    var roll: DialScreen.Roll?
    var rollTracks: [Int: [DialRollTrack]] = [:]
    let rollClock = MotionClock()
    /// The render state and its transitions (frame shown, frame on the GPU, frame waiting for a draw); `draw` paints.
    var frames = DialFrames()
    typealias FrameInFlight = DialFrames.InFlight
    typealias FrameStep = DialFrames.Step
    static func step(wanted: String, shown: String, rolling: Bool, ending: Bool, gliding: Bool = false, background: Bool,
                     inFlight: FrameInFlight) -> FrameStep {
        DialFrames.step(wanted: wanted, shown: shown, rolling: rolling, ending: ending, gliding: gliding,
                        background: background, inFlight: inFlight)
    }
    var inFlight: FrameInFlight { frames.inFlight }
    /// A frame is being rendered off the main thread.
    var rendering: Bool { frames.inFlight != .none }
    /// The frame being rendered off the main thread is a rolling one (not the settled frame that ends a roll).
    var renderingRoll: Bool { frames.inFlight == .rolling }
    var arrived: DialFrames.Arrived? { get { frames.arrived } set { frames.arrived = newValue } }
    var renderGeneration: Int { frames.generation }
    var drawnText: String? { get { frames.drawnText } set { frames.drawnText = newValue } }
    var drawnRoll: DialScreen.Roll? { get { frames.drawnRoll } set { frames.drawnRoll = newValue } }
    var image: NSImage? { get { frames.image } set { frames.image = newValue } }
    var imageKey: String { get { frames.imageKey } set { frames.imageKey = newValue } }
    var renderingError: Error? { get { frames.error } set { frames.error = newValue } }
    /// Checks force the off-main-thread path (their windows are not visible); nil follows the window.
    var renderInBackground: Bool?
    /// Set only while a direct change (VoiceOver ±5, a typed duration) is being applied: the text change it causes,
    /// which the session screen makes synchronously, changes in place; nothing outlives the call.
    var changingInPlace = false
    /// Mode the current clock text belongs to; a text change that comes with a mode change never rolls.
    var textStopwatch = false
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
    let editor = NSTextField()
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { !active && !stopwatch && !prepared }
    init(graphics: DialGraphics) {
        self.graphics = graphics
        super.init(frame: .zero)
        // Its own layer, redrawn only when the dial asks: drawing advances its render state, so an ancestor's
        // redraw must never draw it outside its own display cycle.
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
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
    /// Drawing also advances the render state (adopting an arrived frame, starting or dropping renders), so the dial
    /// is only drawn by its own display cycle: callers must not capture it with `cacheDisplay` or print it mid-roll.
    override func draw(_ dirtyRect: NSRect) {
        let text = editor.isHidden ? clockText : editor.stringValue + ":00"
        let selection = (editor.currentEditor() as? NSTextView)?.selectedRange()
        let desiredPixels = bounds.width * (window?.backingScaleFactor ?? 2)
        let pixels = desiredPixels <= 600 ? 600 : Int(ceil(desiredPixels / 64)) * 64
        let displayP3 = rendersDisplayP3
        frames.adoptArrived()
        let shownRoll = editor.isHidden ? roll : nil
        // The settled key is built first, so the state a roll settles to is known without parsing the full key.
        let settledKey = "\(pixels)|\(displayP3)|\(text)|\(String(describing: selection))|\(paused)|\(active)|\(angle)|\(held)|"
        let key = settledKey + (shownRoll.map { "\($0.cells.sorted { $0.key < $1.key })" } ?? "")
        let ending = shownRoll == nil && frames.drawnRoll != nil && editor.isHidden
        let gliding = layer?.animation(forKey: Motion.moveKey) != nil
        switch frames.plan(key: key, text: text, roll: shownRoll, ending: ending, gliding: gliding,
                           background: renderInBackground ?? (window?.isVisible == true)) {
        case .renderInBackground(let generation, let kind):
            graphics.render(text: text, paused: paused, running: active, angle: angle, held: held, pixelSize: pixels, roll: shownRoll, displayP3: displayP3) { [weak self] rendered in
                guard let self else { return }
                switch self.frames.completed(rendered, started: generation, kind: kind, key: key, text: text, roll: shownRoll) {
                case .stale, .arrived: break
                case .rollingFailed:
                    self.settleRoll(); self.frames.retrySettled()
                case .settledFailed:
                    self.settleRoll(); self.frames.failedSettled(key: settledKey, text: text, error: DialGraphicsFailure.command)
                }
                self.needsDisplay = true
            }
        case .renderNow:
            frames.shown(Result { try graphics.image(text: text, paused: paused, running: active, angle: angle, held: held, editing: editor.isHidden ? nil : selection, pixelSize: pixels, roll: shownRoll, displayP3: displayP3) },
                         key: key, text: text, roll: shownRoll)
        case .drawShown:
            break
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
    /// In a Display P3 window (the shell's main window) the image is rendered in P3, so composing it in `draw` is a
    /// copy, not a colour conversion; any other window gets a device-RGB image, matched by Core Graphics as before.
    var rendersDisplayP3: Bool { window?.colorSpace?.cgColorSpace?.name == CGColorSpace.displayP3 }
    /// Hidden (also when an ancestor hides: another tab): the roll is over, and nothing of it counts as drawn, so the
    /// first draw on reappearing is the settled frame, drawn at once, never a stale rolling image.
    override func viewDidHide() {
        super.viewDidHide()
        settleRoll(); drawnRoll = nil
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
