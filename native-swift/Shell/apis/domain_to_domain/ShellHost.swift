import AppKit

public final class ShellHost: NSObject {
    public let view: ShellHostView
    public internal(set) var presentation: ShellPresentation
    let commands: any ShellCommands
    let reading: any ShellReading
    let clock: any ShellClock
    let content: ShellContent
    let factories: ShellAdapterFactories
    let action: (ShellAction) throws -> Void
    var pulseSource: (any ShellPulseSource)?
    var surfaces: [any ShellStatusSurface] = []
    var lastRender = -Double.infinity
    var noticeDeadline: Double?
    var undoAction: (() throws -> Void)?
    /// What ⌘Z takes back, in the order it was done, whether or not its notice is still up. `action` nil: that change still waits
    /// for its answer.
    struct UndoStep { let id: UUID; var message: String, action: (() throws -> Void)?, own = false }
    var undoSteps: [UndoStep] = []
    /// Steps gone with a forgotten order: an answer that comes late does not put one back in.
    var lateSteps: Set<UUID> = []
    /// The step the notice on screen offers.
    var noticeStep: UUID?
    /// False while the notice button runs another action (`offer`): ⌘Z never runs it.
    var noticeUndoes = true
    var running = false
    var calendarPopover: NSPopover?
    var completionDeadline: Double?
    var completionID: String?
    /// The session last seen running or paused: only its own record can show as finished (a discarded one leaves none).
    var lastActiveID: String?
    var pulsing = false
    public var renderingAllowed = true
    public var windowVisible = false
    public var applicationActive = false
    public var lifecycleSuspension: (() throws -> Void)?
    public var onShow: () -> Void = {}
    public var onHide: () -> Void = {}
    public var onForeground: () -> Void = {}
    public var onError: (Error) -> Void = { _ in }
    public var shortcutsProtected: () -> Bool = { false }
    public var notchEnabled: () -> Bool = { true }
    public var toggleNotch: () -> Void = {}
    /// ⌘K, when a content offers a command panel (the organizer's capture). nil leaves the key unhandled.
    public var onCommandK: (() -> Void)?
    /// ⌘↵ with nothing under way: the content starts what comes next. nil: a session without a name.
    public var onStartNext: (() -> Void)?
    /// The window with the keyboard (seam for the hidden checks).
    var keyWindow: () -> NSWindow? = { NSApp.keyWindow }
    var active: () -> Bool = { NSApp.isActive }
    /// The capture, Ajustes and the editors keep their own ⌘↵ and ⌘.: the menu's are the main window's. With no window known
    /// to have the keyboard they are the menu's only while the app is in front (⌥Space opens the capture over another one).
    var ownsKeyboard: Bool { keyWindow().map { $0 === view.window } ?? active() }
    /// «Buscar…» (⌘F) in Edición.
    public var onSearch: () -> Void = {}
    /// The single screen's «Visualización» menu (navigation and view), from the content; nil: no menu.
    public var viewMenuItems: (() -> [NSMenuItem])?
    /// «Tarea» and «Bloque»: what can be done with the one chosen, filled in each time they open.
    public var choiceMenus: [(title: String, items: () -> NSMenu)] = []
    var liveMenus: [ShellLiveMenu] = []
    /// The view Ajustes shows; its closure closes the popover.
    public var settingsPanel: (@escaping () -> Void) -> NSView = { _ in NSView() }
    /// What that view has changed and not saved, as it is told when it closes; nil: nothing.
    public var settingsUnsaved: (NSView) -> String? = { _ in nil }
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
                content: ShellContent,
                factories: ShellAdapterFactories, action: @escaping (ShellAction) throws -> Void = { _ in }) throws {
        self.commands = commands; self.reading = reading; self.clock = clock; self.content = content
        self.factories = factories; self.action = action
        presentation = ShellPresentation(phase: "ready", clock: "", objective: "", worked: "", mode: "timer")
        view = ShellHostView(content: content.view)
        super.init()
        view.host = self
        view.undo = { [weak self] in self?.undoNotice() }
        refresh()
    }
    deinit { pulseSource?.stop(); surfaces.forEach { $0.stop() } }
    func failed(_ error: Error) {
        notify("No se ha podido guardar. Mantén la app abierta."); onError(error)
    }
}
