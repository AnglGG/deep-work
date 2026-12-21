import AppKit
import NativeApp
import CalendarDomain
import Sessions
import SessionUI
import HistoryUI
import CalendarUI
import SoundDomain
import SoundUI
import AppShell
import Progress

@MainActor public final class DesktopApplication {
    public let runtime: NativeRuntime
    private let clock: any SessionClock
    private let exportDestination: (any ProgressExportDestination)?
    private let importFiles: (@escaping ([URL]) -> Void) -> Void
    private let notices = DesktopHistoryNotices()
    var _session: SessionScreen?
    var _sessionContext: DesktopSessionContext?
    var _history: HistoryScreen?
    var _calendar: CalendarScreen?
    var _soundPanel: SoundPanel?
    /// Legacy screens: eagerly built without an organizer; built lazily on first access in the single-screen organizer
    /// so it never initializes Metal (the 3D dial), History rows, SoundPanel or CalendarTimeline at launch.
    public var session: SessionScreen {
        if let existing = _session { return existing }
        let created = try! makeSession()
        _session = created
        wireSession(created)
        return created
    }
    var sessionContext: DesktopSessionContext {
        if let existing = _sessionContext { return existing }
        let created = DesktopSessionContext(session: session, runtime: runtime)
        _sessionContext = created
        return created
    }
    public var history: HistoryScreen {
        if let existing = _history { return existing }
        let created = HistoryScreen(reading: runtime.sessions, commands: runtime.history, progress: runtime.progress,
            exportDestination: exportDestination,
            calendarOptions: { [weak self] in self?.calendar.settingsLink { [weak self] in self?.shell?.showCalendarSettings() } ?? NSView() },
            transparent: true, notice: { [notices] in notices.show($0, undo: $1, kind: $2) })
        _history = created
        return created
    }
    public var calendar: CalendarScreen {
        if let existing = _calendar { return existing }
        let created = CalendarScreen(controller: runtime.calendar, presentationNow: { [clock] in Date(timeIntervalSince1970: clock.now / 1000) }, finishedPlanKeys: { [runtime] in
            Set(runtime.sessions.records().filter { $0.phase == "finished" }.compactMap { PlannedEvents.event($0)?.planKey })
        }) { [runtime] plan in
            try runtime.commands.startPrepared(runtime.calendar.preparedSession(plan.plannedEvent, fromSchedule: true, minutes: plan.minutes, until: plan.limitEvent, objective: plan.objective))
        }
        _calendar = created
        wireCalendar(created)
        if let screen = organizer?.screen, screen.overlay == nil { screen.overlay = created }
        return created
    }
    public let sound: SoundController
    public var soundPanel: SoundPanel {
        if let existing = _soundPanel { return existing }
        let created = SoundPanel(controller: sound, importFiles: importFiles)
        created.externallyHosted = true
        created.onDismiss = { [weak self] in self?.shell?.view.closeSound() }
        _soundPanel = created
        return created
    }
    public private(set) var shell: ShellHost!
    public var systemAction: (ShellAction) throws -> Void = { _ in }
    public let preparation: DesktopPreparation
    /// The organizer window content (tasks, planner, AI) when its services are given; the calendar screen otherwise.
    let organizer: DesktopOrganizer?

    private func makeSession() throws -> SessionScreen {
        try SessionScreen(commands: runtime.commands, reading: runtime.sessions, dark: false, chrome: .shellOwned,
            presentationNow: { [clock] in Date(timeIntervalSince1970: clock.now / 1000) })
    }

    public init(runtime: NativeRuntime, clock: any SessionClock, engine: any SoundEngine,
                factories: ShellAdapterFactories, exportDestination: (any ProgressExportDestination)? = nil,
                importFiles: @escaping (@escaping ([URL]) -> Void) -> Void = { $0([]) },
                organizer services: OrganizerServices? = nil) throws {
        self.runtime = runtime; self.clock = clock
        self.exportDestination = exportDestination; self.importFiles = importFiles
        sound = try SoundController(storage: runtime.document.soundSettings(), engine: engine,
            audioControl: runtime.sessions, now: { clock.now / 1000 })
        preparation = DesktopPreparation(calendar: runtime.calendar)
        organizer = services.map { DesktopOrganizer(services: $0, runtime: runtime, now: { Date(timeIntervalSince1970: clock.now / 1000) }) }

        let slots: ShellSlots
        if let organizer {
            let screen = organizer.screen
            screen.overlayVisible = { [weak self] in self?._calendar?.isEditing ?? false }
            let calendarContent = ShellContent(view: screen, refresh: { [weak organizer] in organizer?.render() },
                // Light or dark as the shell's appearance (button, menu or system); the screen plays the transition.
                appearance: { [weak self, weak organizer] dark in self?._calendar?.setDark(dark); organizer?.appearanceChanged(dark) },
                pulse: { [weak screen] in screen?.refreshOverlay() },
                needsPulse: { [weak screen, weak self] in (self?._calendar?.isEditing ?? false) || screen?.overlay?.isHidden == false },
                // The organizer shows minutes: the 1 s pulse renders it again only when the minute changes.
                tick: { [weak organizer] in organizer?.renderIfMinuteChanged() })
            var built = ShellSlots(
                session: ShellContent(view: NSView()),
                history: ShellContent(view: NSView()),
                calendar: calendarContent,
                sound: ShellContent(view: NSView()))
            built.calendarSettings = { [weak self, weak organizer] dismiss in
                guard let self, let organizer else { return NSView() }
                return organizer.settingsPanel(calendar: self.calendar.settingsView(note: DesktopOrganizer.calendarNote, onDismiss: dismiss))
            }
            slots = built
        } else {
            let session = try makeSession()
            _session = session
            let sessionContext = DesktopSessionContext(session: session, runtime: runtime)
            _sessionContext = sessionContext
            let calendar = self.calendar
            let history = self.history
            let soundPanel = self.soundPanel
            let calendarContent = ShellContent(view: calendar, refresh: { [weak calendar] in calendar?.render() },
                appearance: { [weak calendar] in calendar?.setDark($0) })
            var built = ShellSlots(session: ShellContent(view: sessionContext, refresh: { [weak session] in session?.refresh() },
                appearance: { [weak sessionContext] in sessionContext?.appearance($0) },
                focusPrimary: { [weak session] in session?.focusPrimaryControl() },
                command: { [weak session, weak runtime] action in
                    if action == .toggle, runtime?.sessions.snapshot().active == nil { session?.beginSession(); return true }
                    return false
                }, pulse: { [weak session] in
                    // The shell schedules clock rendering; this pulse only expires transient UI.
                    if session?.needsPresentationPulse == true { session?.refresh() }
                },
                needsPulse: { [weak session] in session?.needsPresentationPulse ?? false }),
                history: ShellContent(view: history, refresh: { [weak history] in history?.refresh() },
                    appearance: { [weak history] in history?.setDark($0) }),
                calendar: calendarContent,
                sound: ShellContent(view: soundPanel, refresh: { [weak soundPanel] in soundPanel?.refresh() },
                    appearance: { [weak soundPanel] in soundPanel?.appearance = NSAppearance(named: $0 ? .darkAqua : .aqua) }))
            built.calendarSettings = { [weak calendar] dismiss in calendar?.settingsView(onDismiss: dismiss) ?? NSView() }
            slots = built
        }

        shell = try ShellHost(commands: runtime.commands, reading: runtime.sessions, clock: clock,
            appearance: runtime.document.appearanceSettings(), slots: slots, factories: factories,
            action: { [weak self] in try self?.route($0) })
        notices.host = shell
        organizer?.shell = shell
        if let organizer {
            // One screen: the organizer is the window; the notch keeps the timer.
            shell.singleScreen = true
            shell.settingsTitle = "Ajustes…"
            shell.settingsButton = organizer.screen.settings
            shell.onCommandK = { [weak organizer] in organizer?.openCapture() }
            shell.viewMenuItems = { [weak organizer] in organizer?.viewMenuItems() ?? [] }
        } else {
            organizer?.session = _session
        }
        shell.checkpointOnPulse = false // Sessions.tick owns the durable checkpoint policy.
        connect()
    }
}
