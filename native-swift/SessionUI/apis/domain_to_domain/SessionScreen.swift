import AppKit

public enum SessionChrome { case reference, shellOwned }

public final class SessionScreen: NSView {
    let commands: any SessionCommands & SessionCompletionCommands
    let reading: any SessionsReading
    let dial: NativeDial
    let objective = SessionObjective()
    let note = NSTextField()
    var completionID: String?
    var buttons: [String: SessionButton] = [:]
    var configuration = SessionConfiguration()
    let chrome: SessionChrome
    var dark: Bool
    var message = ""
    public override var isFlipped: Bool { true }
    public init(commands: any SessionCommands & SessionCompletionCommands, reading: any SessionsReading, dark: Bool, chrome: SessionChrome = .reference) throws {
        self.commands = commands
        self.reading = reading
        self.dark = dark
        self.chrome = chrome
        dial = NativeDial(graphics: try DialGraphics())
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 660))
        objective.placeholderString = "¿En qué vas a trabajar?"
        objective.font = .systemFont(ofSize: 14)
        objective.isBezeled = false
        objective.focusRingType = .exterior
        objective.setAccessibilityLabel("Objetivo de la sesión (opcional)")
        addSubview(objective)
        addSubview(dial)
        dial.changed = { [weak self] value in self?.configure(minutes: value) }
        buildControls()
        buildCompletionControls()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    func perform(_ action: () throws -> Void) {
        do {
            try action()
            message = ""
        }
        catch { message = "No se ha podido guardar. Mantén la app abierta." }
        refresh()
    }
    func configure(minutes: Int? = nil, mode: String? = nil, kind: String? = nil) {
        let value = SessionConfiguration(minutes: minutes ?? configuration.minutes,
            mode: mode ?? configuration.mode, kind: kind ?? configuration.kind)
        perform { try commands.configure(value) }
    }
    public func refresh() {
        let state = reading.snapshot()
        configuration = state.configuration
        dial.minutes = state.configuration.minutes
        dial.active = state.active != nil
        dial.paused = state.active?.phase == "paused"
        dial.clockText = DurationRules.clock(milliseconds: configuration.mode == "stopwatch" ? state.elapsedMs : state.remainingMs)
        if !dial.held { dial.angle = Double(state.configuration.minutes * 2) }
        dial.progress = state.active.map { state.elapsedMs / $0.targetMs } ?? 0
        dial.kind = state.active?.kind == "shallow" ? "superficial" : "profundo"
        dial.needsDisplay = true
        objective.isEnabled = state.active == nil
        objective.isHidden = state.active?.objective.isEmpty == true
        if let active = state.active { objective.stringValue = active.objective }
        objective.textColor = SessionStyle.color(dark ? 0.929 : 0.086)
        objective.dark = dark
        objective.backgroundColor = SessionStyle.color(dark ? 0.114 : 0.937)
        for (key, button) in buttons {
            button.dark = dark
            if ["start", "pause", "finish"].contains(key) {
                button.isHidden = key == "start" ? state.active != nil : state.active == nil
            } else { button.isEnabled = state.active == nil }
            if ["timer", "stopwatch", "25", "50", "90", "edit"].contains(key) { button.isHidden = state.active != nil }
            button.needsDisplay = true
        }
        refreshCompletion()
        buttons["pause"]?.title = dial.paused ? "Continuar" : "Pausar"
        buttons["timer"]?.selected = configuration.mode == "timer"
        buttons["stopwatch"]?.selected = configuration.mode == "stopwatch"
        buttons["deep"]?.isHidden = state.active != nil
        buttons["shallow"]?.isHidden = state.active != nil
        needsDisplay = true
    }
    public func pulse() { perform { try commands.tick() } }
    public func setObjective(_ value: String) { objective.stringValue = String(value.prefix(180)) }
}
