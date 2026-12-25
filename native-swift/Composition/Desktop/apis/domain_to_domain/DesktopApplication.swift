import AppKit
import NativeApp
import CalendarDomain
import CalendarUI
import Sessions
import AppShell

/// The app's one screen: the organizer fills the shell's window and the notch carries the timer.
@MainActor public final class DesktopApplication {
    public let runtime: NativeRuntime
    // Always built; implicitly unwrapped only because the checks write `shell!` and `organizer!`.
    public let shell: ShellHost!
    public var systemAction: (ShellAction) throws -> Void = { _ in }
    let organizer: DesktopOrganizer!

    public init(runtime: NativeRuntime, clock: any SessionClock, factories: ShellAdapterFactories, organizer services: OrganizerServices) throws {
        self.runtime = runtime
        let organizer = DesktopOrganizer(services: services, runtime: runtime, now: { Date(timeIntervalSince1970: clock.now / 1000) })
        self.organizer = organizer
        var route: (ShellAction) throws -> Void = { _ in }
        shell = try ShellHost(commands: runtime.commands, reading: runtime.sessions, clock: clock,
            content: ShellContent(view: organizer.screen, refresh: { [weak organizer] in organizer?.render() },
                // The organizer shows minutes: the 1 s pulse renders it again only when the minute changes.
                tick: { [weak organizer] in organizer?.renderIfMinuteChanged() }),
            factories: factories, action: { try route($0) })
        route = { [weak self] in try self?.route($0) }
        organizer.shell = shell
        shell.settingsPanel = { [weak organizer] dismiss in
            guard let organizer else { return NSView() }
            return organizer.settingsPanel(calendar: calendarSettingsView(controller: runtime.calendar, note: DesktopOrganizer.calendarNote, onDismiss: dismiss))
        }
        shell.settingsUnsaved = { ($0 as? OrganizerSettingsPanel)?.unsaved }
        shell.onCommandK = { [weak organizer] in organizer?.openCapture() }
        shell.onStartNext = { [weak organizer] in organizer?.startNext() }
        shell.onSearch = { [weak organizer] in organizer?.openCapture(searching: true) }
        shell.viewMenuItems = { [weak organizer] in organizer?.viewMenuItems() ?? [] }
        shell.choiceMenus = [("Tarea", { [weak organizer] in organizer?.screen.column.taskMenu() ?? NSMenu() }),
                             ("Bloque", { [weak organizer] in organizer?.screen.planner.blockMenu() ?? NSMenu() })]
        runtime.drawsFirst = true
        shell.lifecycleSuspension = { [weak runtime] in try runtime?.commands.suspend(); runtime?.settleNow() }
        shell.onForeground = { [weak self] in self?.resumeForeground() }
        runtime.onChange = { [weak self] in self?.refresh() }
        // One session command publishes its change to the calendar and to the screens: the planner renders once,
        // after all of it, instead of once per notice.
        let changed = runtime.commands.changed
        runtime.commands.changed = { [weak organizer] in organizer?.coalescingRenders(changed) }
        runtime.calendar.onChange = { [weak organizer] _ in organizer?.renderSoon() }
        runtime.calendar.onKept = { [weak organizer] copy, original in organizer?.keep(original, insteadOf: copy) }
        refresh()
    }
    func route(_ action: ShellAction) throws {
        if action == .undo { shell.undoLast() } else { try systemAction(action) }
    }
    public func start() throws {
        organizer.openSaved()
        try runtime.commands.recoverReview()
        do { try runtime.replay() } catch { runtime.onError(error) }
        runtime.calendar.refresh()
        refresh()
        shell.start()
        Task { await organizer.start() }
    }
    public func refresh() {
        shell.refresh(); organizer.render(); organizer.sessionChanged()
    }
    func resumeForeground() {
        runtime.calendar.handleChange(.foreground)
        do { try runtime.replay() } catch { runtime.onError(error) }
    }
}
