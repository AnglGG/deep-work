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
    public init(runtime: NativeRuntime, clock: any SessionClock, engine: any SoundEngine,
                factories: ShellAdapterFactories, exportDestination: (any ProgressExportDestination)? = nil,
                importFiles: @escaping (@escaping ([URL]) -> Void) -> Void = { $0([]) }) throws {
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
            calendar: ShellContent(view: calendar, refresh: { [weak calendar] in calendar?.render() },
                appearance: { [weak calendar] in calendar?.setDark($0) }),
            sound: ShellContent(view: soundPanel, refresh: { [weak soundPanel] in soundPanel?.refresh() },
                appearance: { [weak soundPanel] in soundPanel?.appearance = NSAppearance(named: $0 ? .darkAqua : .aqua) }))
        slots.calendarSettings = { [weak calendar] dismiss in calendar?.settingsView(onDismiss: dismiss) ?? NSView() }
        shell = try ShellHost(commands: runtime.commands, reading: runtime.sessions, clock: clock,
            appearance: runtime.document.appearanceSettings(), slots: slots, factories: factories,
            action: { [weak self] in try self?.route($0) })
        openCalendarSettings = { [weak shell] in shell?.showCalendarSettings() }
        notices.host = shell
        shell.checkpointOnPulse = false // Sessions.tick owns the durable checkpoint policy.
        connect()
    }
}
