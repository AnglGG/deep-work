import AppKit
@testable import DesktopComposition
import NativeApp
@testable import AppShell
@testable import CalendarUI

/// Ajustes › Calendarios through the composed app: access is asked only on a press, and what is saved survives a restart
/// without touching the session in progress.
@MainActor func calendarSettingsChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake()
    service.permission = .unknown
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    let app = try composedApp(root, runtime, clock)
    try runtime.commands.start(objective: "Conservar sesión")
    let active = runtime.sessions.snapshot().active
    func open() -> CalendarChooser {
        app.shell.showCalendarSettings()
        let panel = app.shell.calendarPopover!.contentViewController!.view as! OrganizerSettingsPanel
        return panel.calendars as! CalendarChooser
    }
    let chooser = open()
    try check("Opening Ajustes asks for no permission", service.requests == 0 && runtime.sessions.snapshot().active == active)
    chooser.buttons[1].performClick(nil)
    try check("The permission is asked on Ángel's press", service.requests == 1)
    chooser.enabled.state = .on; chooser.destination.selectItem(at: 0)
    chooser.visible.forEach { $0.state = .off }; chooser.visible.last?.state = .on
    chooser.buttons[0].performClick(nil)
    let saved = runtime.calendar.settings
    try check("«Guardar» keeps the destination apart from the visible calendars", saved.enabled && saved.destination == "work" && saved.visibleIDs == ["readonly"])
    app.shell.calendarPopover?.close()
    let reopened = open()
    try check("Ajustes reopens with what was saved", reopened.enabled.state == .on && reopened.visible.last?.state == .on)
    app.shell.calendarPopover?.close()
    let restarted = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: CalendarServiceFake())
    try check("The calendar settings survive a restart with the session untouched", restarted.calendar.settings.visibleIDs == ["readonly"]
        && restarted.calendar.settings.destination == "work" && restarted.sessions.snapshot().active?.id == active?.id)
    try check("The app menu opens Ajustes with ⌘,", app.shell.makeMenu().items[0].submenu!.items.contains { $0.title == "Ajustes…" && $0.keyEquivalent == "," })
}
