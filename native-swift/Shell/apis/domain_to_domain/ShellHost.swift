import AppKit

public final class ShellHost: NSObject, ShellOutput {
    public let view: ShellHostView
    public private(set) var destination: ShellDestination = .session
    public internal(set) var presentation: ShellPresentation
    let commands: any ShellCommands
    let reading: any ShellReading
    let clock: any ShellClock
    let slots: ShellSlots
    let appearanceController: AppearanceController
    let factories: ShellAdapterFactories
    let action: (ShellAction) throws -> Void
    var pulseSource: (any ShellPulseSource)?
    var surfaces: [any ShellStatusSurface] = []
    var lastCheckpoint: Double
    var lastRender = -Double.infinity
    var noticeDeadline: Double?
    var undoAction: (() throws -> Void)?
    /// False while the notice button runs another action (`offer`): ⌘Z never runs it.
    var noticeUndoes = true
    var running = false
    var calendarPopover: NSPopover?
    var completionDeadline: Double?
    var completionID: String?
    /// The session last seen running or paused: only its own record can show as finished (a discarded one leaves none).
    var lastActiveID: String?
    var dailyTotals = ShellDailyTotals()
    var pulsing = false
    /// End of the current «Descanso» (clock ms); nil when not on a break.
    var restUntil: Double?
    public static let restMinutes = 5
    public var soundPresentation = ShellSoundPresentation() { didSet {
        for surface in surfaces { (surface as? any ShellSoundSurface)?.updateSound(soundPresentation) }
    } }
    public var systemDark = false { didSet { applyAppearance() } }
    public var renderingAllowed = true
    public var windowVisible = false
    public var applicationActive = false
    public var audioNeedsPulse = false { didSet { reconcilePulse() } }
    public var checkpointOnPulse = true
    public var lifecycleSuspension: (() throws -> Void)?
    public var forceSoundPause: () throws -> Void = {}
    public var pollSound: () -> Void = {}
    public var onShow: () -> Void = {}
    public var onHide: () -> Void = {}
    public var onAppearance: (ShellAppearance) -> Void = { _ in }
    public var onForeground: () -> Void = {}
    public var onError: (Error) -> Void = { _ in }
    public var shortcutsProtected: () -> Bool = { false }
    public var notchEnabled: () -> Bool = { true }
    public var toggleNotch: () -> Void = {}
    public var objective: () -> String = { "" }
    /// ⌘K, when a content offers a command panel (the organizer's capture). nil leaves the key unhandled.
    public var onCommandK: (() -> Void)?
    /// The single screen's «Visualización» menu (navigation, view, legend, appearance), from the content; nil: no menu.
    public var viewMenuItems: (() -> [NSMenuItem])?
    /// Title of the menu item that opens `slots.calendarSettings`.
    public var settingsTitle = "Calendario…"
    /// A visible button of the content that opens Ajustes (the organizer's gear): the popover points at it.
    public weak var settingsButton: NSView?
    /// The host notice shown in the notch while no session is open (close the day), if any.
    public private(set) var notchNotice: ShellNotchNotice?
    /// «Controles del bloque» (⌘⇧B in the app menu): the notch takes the keyboard on «Pausar»
    /// (`SystemNotchSurface.focusControls`). False with no notch surface or nothing to open.
    @discardableResult public func focusNotch() -> Bool {
        surfaces.contains { ($0 as? SystemNotchSurface)?.focusControls() == true }
    }
    public func showNotchNotice(_ notice: ShellNotchNotice?) {
        notchNotice = notice
        for surface in surfaces { (surface as? any ShellNoticeSurface)?.showNotice(notice) }
    }
    public init(commands: any ShellCommands, reading: any ShellReading, clock: any ShellClock,
                appearance: any ShellAppearanceStorage, slots: ShellSlots,
                factories: ShellAdapterFactories, action: @escaping (ShellAction) throws -> Void = { _ in }) throws {
        self.commands = commands; self.reading = reading; self.clock = clock; self.slots = slots
        self.factories = factories; self.action = action
        appearanceController = try AppearanceController(appearance)
        lastCheckpoint = clock.now
        presentation = ShellPresentation(phase: "ready", clock: "", objective: "", worked: "", mode: "timer", today: "")
        view = ShellHostView(slots: slots)
        super.init()
        view.host = self
        view.navigate = { [weak self] in self?.navigate($0) }
        view.perform = { [weak self] in self?.perform($0) }
        view.options = { [weak self] in self?.showOptions() }
        view.undo = { [weak self] in self?.undoNotice() }
        systemDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        applyAppearance(); refresh()
    }
    deinit { pulseSource?.stop(); surfaces.forEach { $0.stop() } }
    public var appearance: ShellAppearance { appearanceController.mode }
    public func update(_ status: ShellStatus) {
        // ShellSessionStatus is presentation only. Session records remain in SessionsReading.
        refresh(status: status, render: !pulsing && renderingAllowed)
    }
    /// One screen and one AI (the organizer in the calendar slot): no Sesión/Historial tabs, music or mini timer;
    /// the notch keeps the timer. Set once by composition.
    public var singleScreen: Bool {
        get { view.singleScreen }
        set { view.singleScreen = newValue; if newValue { navigate(.calendar) }; applyAppearance(); refresh() }
    }
    public func navigate(_ requested: ShellDestination) {
        guard view.modalContent() == nil else { return }
        let target = view.singleScreen ? .calendar : requested
        destination = target; view.select(target); content(target).refresh(); refresh()
    }
    func content(_ target: ShellDestination) -> ShellContent {
        switch target { case .session: return slots.session; case .history: return slots.history; case .calendar: return slots.calendar }
    }
    public func chooseAppearance(_ mode: ShellAppearance) {
        do {
            try appearanceController.choose(mode)
            // A fixed theme stops tracking the system: read it again when following it once more.
            let system = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if mode == .system, system != systemDark { systemDark = system } else { applyAppearance() }
        }
        catch { failed(error) }
    }
    func applyAppearance() {
        let dark = appearanceController.isDark(system: systemDark)
        view.dark = dark; view.appearance = appearanceController.native
        for item in [slots.session, slots.history, slots.calendar, slots.sound] { item.appearance(dark) }
        onAppearance(appearance); view.needsDisplay = true
    }
    func failed(_ error: Error) {
        notify("No se ha podido guardar. Mantén la app abierta."); onError(error)
    }
}
