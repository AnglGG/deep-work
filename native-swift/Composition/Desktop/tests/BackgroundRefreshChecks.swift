import AppKit
import DesktopComposition
import NativeApp
import AppShell

@MainActor func backgroundRefreshChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), pulse = Pulse(), engine = Engine()
    let runtime = try NativeRuntime(directory: root, clock: clock, service: CalendarServiceFake())
    let desktop = try DesktopApplication(runtime: runtime, clock: clock, engine: engine,
        factories: ShellAdapterFactories(pulse: { pulse }))
    let window = ShellWindowController(host: desktop.shell)
    try desktop.start(); try runtime.commands.start(objective: "CPU fixture")
    defer { desktop.shell.stop() }
    let original = desktop.session.onPresentationChange
    var refreshes = 0
    desktop.session.onPresentationChange = { refreshes += 1; original() }
    desktop.shell.windowVisible = false; desktop.shell.applicationActive = false
    for _ in 0..<60 { clock.now += 1000; pulse.action?() }
    let hidden = refreshes
    try JSONSerialization.data(withJSONObject: ["hiddenRefreshesIn60Pulses": hidden])
        .write(to: root.appendingPathComponent("refresh-counts.json"))
    try check("Background composition respects limited session rendering", hidden <= 12)
    try check("Background session still counts every second", runtime.sessions.snapshot().elapsedMs == 60000)
    desktop.shell.windowVisible = true; desktop.shell.applicationActive = true
    for _ in 0..<10 { clock.now += 1000; pulse.action?() }
    try check("Visible session retains second-by-second refresh", refreshes - hidden >= 10)
    try runtime.commands.finish()
    clock.now += 9000; pulse.action?()
    try check("Background optimization preserves completion expiry", !desktop.session.needsPresentationPulse)
    try check("Background checks never show a window", !window.window.isVisible && !NSApp.isActive)
}
