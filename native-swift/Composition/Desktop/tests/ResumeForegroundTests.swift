import Foundation
import DesktopComposition
import NativeApp
import AppShell

@MainActor func test_shouldReportReplayFailure_whenForegroundReturns(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock()
    let runtime = try NativeRuntime(directory: root, clock: clock, service: CalendarServiceFake())
    let desktop = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(),
        factories: ShellAdapterFactories(pulse: { Pulse() }))
    try runtime.sessions.start(objective: "Foreground fixture")
    let file = root.appendingPathComponent("state.json")
    let backup = root.appendingPathComponent("acknowledged.json")
    let manager = FileManager.default
    try manager.moveItem(at: file, to: backup)
    try manager.createDirectory(at: file, withIntermediateDirectories: false)
    var errors: [Error] = []
    runtime.onError = { errors.append($0) }
    desktop.shell.onForeground()
    try check("Foreground replay exposes storage failure", !errors.isEmpty)
    try check("Failed foreground replay retains pending effect", !(try runtime.document.pendingSessionEffects()).isEmpty)
    try manager.removeItem(at: file)
    try manager.moveItem(at: backup, to: file)
    errors = []
    desktop.shell.onForeground()
    let pending = try runtime.document.pendingSessionEffects()
    try check("Foreground retry drains without losing session", errors.isEmpty && pending.isEmpty && runtime.sessions.snapshot().active != nil)
}
