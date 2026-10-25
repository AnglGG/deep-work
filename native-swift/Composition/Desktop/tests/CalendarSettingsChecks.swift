import AppKit
import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
@testable import AppShell
@testable import CalendarUI

@MainActor func calendarSettingsChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake(), pulse = Pulse()
    service.permission = .unknown
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    let app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { pulse }))
    let window = ShellWindowController(host: app.shell)
    try runtime.commands.start(objective: "Conservar sesión")
    let active = runtime.sessions.snapshot().active
    for target in ShellDestination.allCases {
        let requestsBefore = service.requests
        app.shell.navigate(target)
        let menu = app.shell.makeOptionsMenu(), item = menu.items.first { $0.title == "Calendario…" }!
        item.target?.perform(item.action, with: item)
        let chooser = app.shell.calendarPopover!.contentViewController!.view as! CalendarChooser
        try check("Global Calendar settings stay on \(target) without permission prompt", app.shell.destination == target && service.requests == requestsBefore && runtime.sessions.snapshot().active == active)
        chooser.buttons[1].performClick(nil)
        try check("Unknown permission requested only by deliberate gesture", service.requests == 1)
        chooser.enabled.state = .on; chooser.destination.selectItem(at: 0)
        chooser.visible.forEach { $0.state = .off }; chooser.visible.last?.state = .on
        chooser.buttons[0].performClick(nil)
        let saved = runtime.calendar.settings
        try check("Composed settings commit writable destination and independent readonly selection", saved.enabled && saved.destination == "work" && saved.visibleIDs == ["readonly"])
        app.shell.showCalendarSettings()
        let reopened = app.shell.calendarPopover!.contentViewController!.view as! CalendarChooser
        try check("Composed reopen reads same Calendar owner", reopened.enabled.state == .on && reopened.visible.last?.state == .on)
        for dark in [false, true] {
            app.shell.chooseAppearance(dark ? .dark : .light)
            for size in [NSSize(width: 420, height: 520), NSSize(width: 560, height: 660)] {
                app.shell.view.frame.size = size; app.shell.view.layoutSubtreeIfNeeded()
                reopened.frame = NSRect(x: (size.width-320)/2, y: 64, width: 320, height: 380)
                app.shell.view.addSubview(reopened); reopened.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.window.makeFirstResponder(reopened.buttons[0])
                try snapshot(app.shell.view, root.appendingPathComponent("settings-\(target)-\(dark ? "dark" : "light")-\(Int(size.width)).png"))
                try check("Global settings fit compact host and keep local focus", app.shell.view.bounds.contains(reopened.frame) && window.window.firstResponder === reopened.buttons[0])
                reopened.removeFromSuperview()
            }
        }
        reopened.cancelOperation(nil)
        service.permission = .fullAccess
    }
    let restore = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: CalendarServiceFake())
    try check("Settings persist across real runtime restart without changing session", restore.calendar.settings.visibleIDs == ["readonly"] && restore.calendar.settings.destination == "work" && restore.sessions.snapshot().active?.id == active?.id)
    let appMenu = app.shell.makeMenu().items[0].submenu!
    try check("Application menu exposes Calendar settings with standard shortcut", appMenu.items.contains { $0.title == "Calendario…" && $0.keyEquivalent == "," })
    try check("Settings composed fixture remains hidden", !window.window.isVisible && !NSApp.isActive)
}
