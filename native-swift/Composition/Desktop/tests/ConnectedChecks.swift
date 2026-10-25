import AppKit
import DesktopComposition
import NativeApp
import AppShell
import Sessions
import CalendarDomain
import Progress
import CalendarUI

@MainActor func connectedChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = CalendarServiceFake(), engine = Engine(), pulse = Pulse()
    let iso = ISO8601DateFormatter()
    let event = CalendarEvent(eventID: "plan", calendarID: "work", title: "🎯 Plan real",
        start: iso.string(from: Date(timeIntervalSince1970: clock.now/1000)),
        end: iso.string(from: Date(timeIntervalSince1970: clock.now/1000+1800)))
    service.events = [event]
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    try runtime.commands.configure(SessionConfiguration(minutes: 137, mode: "stopwatch", kind: "deep"))
    let app = try DesktopApplication(runtime: runtime, clock: clock, engine: engine,
        factories: ShellAdapterFactories(pulse: { pulse }), exportDestination: DirectoryProgressExport(directory: root))
    let launch = DesktopLaunch(application: app)
    launch.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    try check("Shared real launch stays hidden", !launch.window.window.isVisible && NSApp.mainMenu != nil)
    for dark in [false, true] {
        app.shell.chooseAppearance(dark ? .dark : .light)
        try snapshot(app.shell.view, root.appendingPathComponent(dark ? "prepared-dark.png":"prepared-light.png"))
        try check("Prepared plan stays inline beside actual session", !app.session.isHidden && find("Empezar bloque    ⌘ ↵", in: app.session) != nil)
        app.shell.perform(.agenda)
        try snapshot(app.shell.view, root.appendingPathComponent(dark ? "agenda-dark.png":"agenda-light.png"))
        try check("Calendar shortcut reveals blocks without duplicated Agenda", app.shell.destination == .calendar && descendants(app.session).allSatisfy { !($0 is CalendarAgendaView) })
        app.shell.navigate(.session)
    }
    try typeObjectiveLocally(app, "Objetivo propio", check)
    app.session.refresh()
    try app.sound.choose(.music)
    engine.confirmed = { runtime.sessions.snapshot().active?.phase == "running" }
    app.session.beginSession()
    try check("Prepared start commits custom objective with link in same record", runtime.sessions.snapshot().active?.objective == "Objetivo propio" && runtime.sessions.snapshot().active?.calendarSync?.values["plannedEvent"] != nil)
    try check("Prepared start preserves free duration and mode", runtime.sessions.snapshot().configuration.minutes == 137 && runtime.sessions.snapshot().configuration.mode == "stopwatch")
    try check("Committed session phase precedes sound playback", engine.snapshot.playing)
    engine.confirmed = { true }
    try app.sound.toggle()
    try check("Music pause writes audioPaused through real Sessions", runtime.sessions.snapshot().active?.audioPaused == true)
    clock.now += 65000; try app.runtime.commands.pause(); try app.runtime.commands.resume()
    try check("Resume respects manually paused audio", !engine.snapshot.playing)
    try app.sound.toggle()
    try app.sound.setPauseSound(false)
    try app.runtime.commands.pause()
    try check("Pause preference keeps listening", engine.snapshot.playing)
    try check("Suspension overrides listening and commits pause", app.shell.suspend() && !engine.snapshot.playing && runtime.sessions.snapshot().active?.phase == "paused")
    try app.runtime.commands.finish()
    try check("Plan remains intact beside actual segment", service.events.contains(event) && service.events.filter(\.isSegment).count == 1)
    app.shell.navigate(.history)
    find("▸ Opciones de historial", in: app.history)!.performClick(nil)
    try check("History has real Calendar options and export", find("Guardar en Calendario", in: app.history) != nil && find("Exportar sesiones", in: app.history) != nil)
    find("Exportar sesiones", in: app.history)!.performClick(nil)
    let exported = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("deep-work.json"))) as! [String: Any]
    let records = exported["sessions"] as! [[String: Any]]
    try check("Export uses committed records from same document", records.count == 1 && records[0]["id"] as? String == runtime.sessions.records()[0].id)
    app.shell.navigate(.session)
    find("♪ Música      ⌄", in: app.shell.view)!.performClick(nil)
    engine.confirmed = { true }
    try app.sound.toggle()
    try check("Free listening works without active session", runtime.sessions.snapshot().active == nil && engine.snapshot.playing)
    try check("Termination persists before stopping", launch.applicationShouldTerminate(NSApp) == .terminateNow && !engine.snapshot.playing)
}
