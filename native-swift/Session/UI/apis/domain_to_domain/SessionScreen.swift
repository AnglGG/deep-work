import AppKit

public enum SessionChrome { case reference, shellOwned }

public final class SessionScreen: NSView {
    let commands: any SessionCommands & SessionCompletionCommands
    let reading: any SessionsReading
    let dial: NativeDial
    let modeHighlight = SessionModeHighlight(), kindHighlight = SessionModeHighlight()
    let modeTrack = SessionFormDecoration(.track), presetDots = SessionFormDecoration(.dots)
    let objective = SessionObjective()
    let note = SessionNote()
    let activeEditor = ActiveSessionEditor()
    lazy var extensionView = SessionExtensionView(screen: self)
    public var extensionWarning: ((Int) -> String)?
    var editingActiveID: String?
    var observedActiveID: String?
    /// The first refresh restores state; only later start/finish changes are presented as transitions.
    var refreshedOnce = false
    /// One-shot: a preparation context the composition shows right after finishing joins the choreography.
    var contextRevealPending = false
    var contextShownForFinish = false
    /// Takes the second click of a double click aimed at a control that just arrived, without focus side effects.
    let clickShield = SessionClickShield()
    public override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        // The second click of a double click on Empezar/Terminar must not land on the control arriving in the
        // same place (Empezar → Pausar). Only that: single clicks, keyboard and VoiceOver act at once.
        // Only the press decides the target (the button then tracks its own release), so only the hit test of that
        // press is shielded: other hit tests during the same event (cursor, tooltips, accessibility) are untouched.
        guard let event = NSApp?.currentEvent, isPress(event, at: point) else { return hit }
        return shield(hit, clickCount: event.clickCount, at: event.timestamp)
    }
    /// The hit test AppKit makes for this left press: same window and the press's own location (in the superview).
    func isPress(_ event: NSEvent, at point: NSPoint) -> Bool {
        guard event.type == .leftMouseDown, let window, event.window === window, let superview else { return false }
        let location = superview.convert(event.locationInWindow, from: nil)
        return abs(location.x - point.x) < 1 && abs(location.y - point.y) < 1
    }
    func shield(_ hit: NSView?, clickCount: Int, at time: TimeInterval) -> NSView? {
        guard shieldsClick(count: clickCount, at: time) else { return hit }
        var view = hit
        while let current = view, current !== self {
            if arrivedControls.contains(where: { $0 === current }) { return clickShield }
            view = current.superview
        }
        return hit
    }
    /// Set on a start/finish caused by this screen's Empezar/Terminar, animated or not (Reduce Motion, occluded window):
    /// a behaviour, not a presentation. A switch from elsewhere (the timer ending, the notch, a shortcut) clears it, so
    /// no click is ever taken that did not follow a click on those buttons.
    var transitionStartedAt: TimeInterval?
    /// When Empezar/Terminar asked for the switch; the refresh that switches consumes it.
    var switchRequestedAt: TimeInterval?
    /// When the presets row of the last finish starts entering; a context shown later joins that row.
    var presetsRowAt: TimeInterval?
    /// Controls that became visible with that start/finish.
    var arrivedControls: [NSView] = []
    /// True for a repeated click within the system double-click interval of the click that changed the screen,
    /// and never longer than the arriving rows take to show: a slow double-click setting (Accessibility) must not
    /// swallow a deliberate click on a control that is already visible.
    func shieldsClick(count: Int, at time: TimeInterval) -> Bool {
        guard count > 1, let began = transitionStartedAt else { return false }
        return time - began < Self.shieldWindow(NSEvent.doubleClickInterval)
    }
    static let shieldLimit = 0.5
    static func shieldWindow(_ doubleClickInterval: TimeInterval) -> TimeInterval { min(doubleClickInterval, shieldLimit) }
    var completionID: String?
    var completionExpires: Date?
    var preparationSource: (any SessionPreparationSource)?
    let contextScroll = NSScrollView()
    let contextBody = SessionContextBody()
    var contextFooter: NSView?
    var contextFooterHeight: CGFloat = 0
    var contextReservedBottom: CGFloat?
    var preparationContext: NSView?
    var preparationContextHeight: CGFloat = 0
    public var onDurationChange: (() -> Void)?
    public var onPreparedStartConflict: ((String) -> Bool)?
    var preparedPreview: PreparedSession?
    var preparedCommands: (any SessionPreparedCommands)?
    var buttons: [String: SessionButton] = [:]
    var configuration = SessionConfiguration()
    let chrome: SessionChrome
    var dark: Bool
    var message = ""
    public var onPreparedObjective: ((String) -> String)?
    public var onPreparedKindChange: ((String) throws -> Void)?
    public var onPresentationChange: () -> Void = {}
    let presentationNow: () -> Date
    var durationErrorTimer: Timer?
    public override var isFlipped: Bool { true }
    public init(commands: any SessionCommands & SessionCompletionCommands, reading: any SessionsReading, dark: Bool, chrome: SessionChrome = .reference, presentationNow: @escaping () -> Date = Date.init) throws {
        self.commands = commands
        self.reading = reading
        self.dark = dark
        self.chrome = chrome
        self.presentationNow = presentationNow
        dial = NativeDial(graphics: try DialGraphics())
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 660))
        // It covers the screen, so a shielded hit test still returns a view containing the point (AppKit's
        // contract); its own hit test is nil, so only `shield` ever returns it.
        clickShield.frame = bounds; clickShield.autoresizingMask = [.width, .height]
        addSubview(clickShield)
        objective.placeholderString = "¿En qué vas a trabajar?"
        objective.font = .systemFont(ofSize: 14)
        objective.isBezeled = false
        objective.focusRingType = .none
        objective.setAccessibilityLabel("Objetivo de la sesión (opcional)")
        addSubview(objective)
        addSubview(dial)
        addSubview(modeTrack); addSubview(presetDots)
        addSubview(modeHighlight); addSubview(kindHighlight)
        // The shared policy: visible, not minimised, not fully occluded, not hidden, Reduce Motion off.
        modeHighlight.animationVisible = { [weak self] in self.map(Motion.canAnimate) ?? false }
        kindHighlight.animationVisible = modeHighlight.animationVisible
        dial.changed = { [weak self] value in self?.configure(minutes: value) }
        dial.invalidDuration = { [weak self] in self?.showDurationError() }
        buildControls()
        buildCompletionControls()
        buildActiveEditor()
        addSubview(extensionView)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    @discardableResult func perform(_ action: () throws -> Void) -> Bool {
        var confirmed = false
        do {
            try action()
            message = completionID == nil ? "" : "Guardado"
            confirmed = true
        }
        catch SessionPreparationFailure.unavailable { message = "El bloque ya no está disponible." }
        catch { message = "No se ha podido guardar. Mantén la app abierta." }
        refresh()
        return confirmed
    }
    @discardableResult func configure(minutes: Int? = nil, mode: String? = nil, kind: String? = nil) -> Bool {
        if preparedPreview != nil, let kind, let onPreparedKindChange {
            return perform { try onPreparedKindChange(kind) }
        }
        let value = SessionConfiguration(minutes: minutes ?? configuration.minutes,
            mode: mode ?? configuration.mode, kind: kind ?? configuration.kind)
        let result = perform { try commands.configure(value) }
        if result, minutes != nil { onDurationChange?() }
        return result
    }
    public func setObjective(_ value: String) { objective.stringValue = String(value.prefix(180)) }
}

/// Swallows a click without moving focus; never visible, never announced.
final class SessionClickShield: NSView {
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
