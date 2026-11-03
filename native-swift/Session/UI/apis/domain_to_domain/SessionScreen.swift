import AppKit

public enum SessionChrome { case reference, shellOwned }

public final class SessionScreen: NSView {
    let commands: any SessionCommands & SessionCompletionCommands
    let reading: any SessionsReading
    let dial: NativeDial
    let modeHighlight = SessionModeHighlight(), kindHighlight = SessionModeHighlight()
    let objective = SessionObjective()
    let note = SessionNote()
    let activeEditor = ActiveSessionEditor()
    lazy var extensionView = SessionExtensionView(screen: self)
    public var extensionWarning: ((Int) -> String)?
    var editingActiveID: String?
    var observedActiveID: String?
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
        objective.placeholderString = "¿En qué vas a trabajar?"
        objective.font = .systemFont(ofSize: 14)
        objective.isBezeled = false
        objective.focusRingType = .none
        objective.setAccessibilityLabel("Objetivo de la sesión (opcional)")
        addSubview(objective)
        addSubview(dial)
        addSubview(modeHighlight); addSubview(kindHighlight)
        modeHighlight.animationVisible = { [weak self] in
            self?.window?.isVisible == true && self?.isHiddenOrHasHiddenAncestor == false
        }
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
