import AppKit
import NativeApp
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
    public let session: SessionScreen
    public let history: HistoryScreen
    public let calendar: CalendarScreen
    public let sound: SoundController
    public let soundPanel: SoundPanel
    public private(set) var shell: ShellHost!
    public var systemAction: (ShellAction) throws -> Void = { _ in }
    let sessionContext: DesktopSessionContext
    public let preparation: DesktopPreparation
    /// The organizer window content (tasks, planner, AI) when its services are given; the calendar screen otherwise.
    let organizer: DesktopOrganizer?
    public init(runtime: NativeRuntime, clock: any SessionClock, engine: any SoundEngine,
                factories: ShellAdapterFactories, exportDestination: (any ProgressExportDestination)? = nil,
                importFiles: @escaping (@escaping ([URL]) -> Void) -> Void = { $0([]) },
                organizer services: OrganizerServices? = nil) throws {
        self.runtime = runtime
        sound = try SoundController(storage: runtime.document.soundSettings(), engine: engine,
            audioControl: runtime.sessions, now: { clock.now / 1000 })
        session = try SessionScreen(commands: runtime.commands, reading: runtime.sessions, dark: false, chrome: .shellOwned,
            presentationNow: { Date(timeIntervalSince1970: clock.now / 1000) })
        sessionContext = DesktopSessionContext(session: session, runtime: runtime)
        preparation = DesktopPreparation(calendar: runtime.calendar)
        calendar = CalendarScreen(controller: runtime.calendar, presentationNow: { Date(timeIntervalSince1970: clock.now / 1000) }, finishedPlanKeys: {
            Set(runtime.sessions.records().filter { $0.phase == "finished" }.compactMap { record in
                guard let raw = record.calendarSync?.values["plannedEvent"], let data = try? JSONEncoder().encode(raw),
                      let event = try? JSONDecoder().decode(CalendarEvent.self, from: data) else { return nil }
                return event.planKey
            })
        }) { plan in
            try runtime.commands.startPrepared(runtime.calendar.preparedSession(plan.plannedEvent, fromSchedule: true, minutes: plan.minutes, until: plan.limitEvent, objective: plan.objective))
        }
        let notices = DesktopHistoryNotices()
        var openCalendarSettings: () -> Void = {}
        history = HistoryScreen(reading: runtime.sessions, commands: runtime.history, progress: runtime.progress,
            exportDestination: exportDestination, calendarOptions: { [weak calendar] in calendar?.settingsLink { openCalendarSettings() } ?? NSView() },
            transparent: true, notice: { notices.show($0, undo: $1, kind: $2) })
        soundPanel = SoundPanel(controller: sound, importFiles: importFiles)
        soundPanel.externallyHosted = true
        organizer = services.map { DesktopOrganizer(services: $0, runtime: runtime, now: { Date(timeIntervalSince1970: clock.now / 1000) }) }
        let calendarContent: ShellContent
        if let organizer {
            let screen = organizer.screen
            screen.overlay = calendar
            screen.overlayVisible = { [weak calendar] in calendar?.isEditing ?? false }
            calendarContent = ShellContent(view: screen, refresh: { [weak organizer] in organizer?.render() },
                // Light or dark as the shell's appearance (button, menu or system); the screen plays the transition.
                appearance: { [weak calendar, weak organizer] dark in calendar?.setDark(dark); organizer?.appearanceChanged(dark) },
                pulse: { [weak screen] in screen?.refreshOverlay() },
                needsPulse: { [weak screen, weak calendar] in (calendar?.isEditing ?? false) || screen?.overlay?.isHidden == false },
                // The organizer shows minutes: the 1 s pulse renders it again only when the minute changes.
                tick: { [weak organizer] in organizer?.renderIfMinuteChanged() })
        } else {
            calendarContent = ShellContent(view: calendar, refresh: { [weak calendar] in calendar?.render() },
                appearance: { [weak calendar] in calendar?.setDark($0) })
        }
        var slots = ShellSlots(session: ShellContent(view: sessionContext, refresh: { [weak session] in session?.refresh() },
            appearance: { [weak sessionContext] in sessionContext?.appearance($0) },
            focusPrimary: { [weak session] in session?.focusPrimaryControl() },
            command: { [weak session, weak runtime] action in
                if action == .toggle, runtime?.sessions.snapshot().active == nil { session?.beginSession(); return true }
                return false
            }, pulse: { [weak session] in
                // The shell schedules clock rendering; this pulse only expires transient UI.
                if session?.needsPresentationPulse == true { session?.refresh() }
            },
            needsPulse: { [weak session] in session?.needsPresentationPulse ?? false }), history: ShellContent(view: history, refresh: { [weak history] in history?.refresh() },
                appearance: { [weak history] in history?.setDark($0) }),
            calendar: calendarContent,
            sound: ShellContent(view: soundPanel, refresh: { [weak soundPanel] in soundPanel?.refresh() },
                appearance: { [weak soundPanel] in soundPanel?.appearance = NSAppearance(named: $0 ? .darkAqua : .aqua) }))
        if let organizer {
            slots.calendarSettings = { [weak calendar, weak organizer] dismiss in
                guard let calendar, let organizer else { return NSView() }
                return organizer.settingsPanel(calendar: calendar.settingsView(onDismiss: dismiss))
            }
        } else {
            slots.calendarSettings = { [weak calendar] dismiss in calendar?.settingsView(onDismiss: dismiss) ?? NSView() }
        }
        shell = try ShellHost(commands: runtime.commands, reading: runtime.sessions, clock: clock,
            appearance: runtime.document.appearanceSettings(), slots: slots, factories: factories,
            action: { [weak self] in try self?.route($0) })
        openCalendarSettings = { [weak shell] in shell?.showCalendarSettings() }
        notices.host = shell
        organizer?.shell = shell; organizer?.session = session
        if let organizer {
            // One screen and one AI: the organizer is the window; the notch keeps the timer.
            shell.singleScreen = true
            shell.settingsTitle = "Ajustes…"
            shell.onCommandK = { [weak organizer] in organizer?.openCapture() }
            shell.onCommandJ = { [weak organizer] in organizer?.toggleClaude() }
        }
        shell.checkpointOnPulse = false // Sessions.tick owns the durable checkpoint policy.
        connect()
    }
}
