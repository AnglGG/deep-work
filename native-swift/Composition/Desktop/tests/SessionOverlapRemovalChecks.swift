import AppKit
import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
@testable import AppShell
@testable import CalendarUI
@testable import SessionUI

@MainActor func sessionOverlapRemovalChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake()
    let now = Date(timeIntervalSince1970: clock.now/1000), iso = ISO8601DateFormatter()
    let upcoming = CalendarEvent(eventID: "next", calendarID: "work", title: "Próximo bloque editable", start: iso.string(from: now.addingTimeInterval(1800)), end: iso.string(from: now.addingTimeInterval(3600)))
    service.events = [upcoming]
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    try runtime.commands.configure(SessionConfiguration(minutes: 60))
    let app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { Pulse() }))
    let window = ShellWindowController(host: app.shell)
    for dark in [false, true] {
        app.shell.chooseAppearance(dark ? .dark : .light)
        for width in [420, 560] {
            app.shell.view.frame.size = NSSize(width: width, height: width == 420 ? 520 : 660)
            for _ in 0..<3 { runtime.calendar.refresh(); service.onChange(.storeChanged); app.refresh() }
            app.shell.view.layoutSubtreeIfNeeded()
            let inline = descendants(app.session).compactMap { $0 as? CalendarPreparationView }.first!
            inline.layoutSubtreeIfNeeded()
            try check("Upcoming margin and movable event cannot restore removed Session block", runtime.calendar.overlappingEvent(minutes: 60) != nil && inline.controls[3].isHidden && inline.controls[4].isHidden && inline.controls[3].frame.isEmpty && inline.controls[4].frame.isEmpty)
            try check("Removed actions reserve no extra height or keyboard targets", app.session.preparationContextHeight == (runtime.calendar.preparedEvent == nil ? 0 : 28) && !inline.controls[3].acceptsFirstResponder && !inline.controls[4].acceptsFirstResponder)
            try snapshot(app.shell.view, root.appendingPathComponent("no-overlap-\(dark ? "dark" : "light")-\(width).png"))
        }
    }
    try check("Removing Session context preserves events and duration", service.events == [upcoming] && runtime.sessions.snapshot().configuration.minutes == 60 && runtime.sessions.records().isEmpty)
    app.session.beginSession()
    try check("Session still starts through Calendar revalidation", runtime.sessions.snapshot().active != nil)
    try check("Removal fixture remains hidden", !window.window.isVisible && !NSApp.isActive)
}
