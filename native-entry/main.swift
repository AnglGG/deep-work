import AppKit
import DesktopComposition

DesktopLaunch.warmUp()
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Deep Work", isDirectory: true)
var launch: DesktopLaunch?
#if UPDATES
var updates: AppUpdates?
#endif
MainActor.assumeIsolated {
    do {
        let desktop = try DesktopProduction.launch(directory: directory, defaults: .standard)
        launch = desktop
        app.delegate = desktop
        #if UPDATES
        // Sparkle: download in the background, install on quit, never during a focus session (running or paused).
        let updater = AppUpdates(focusActive: { [weak desktop] in desktop?.application.runtime.sessions.snapshot().active != nil })
        updates = updater
        let started = desktop.onLaunch
        desktop.onLaunch = { started(); if updater.start() { updater.installMenu(NSApp.mainMenu) } }
        #endif
    } catch {
        // Startup error is visible and recoverable; no alternate document or UI engine.
        let alert = NSAlert(); alert.messageText = "No se pudo abrir Deep Work"
        alert.informativeText = error.localizedDescription; alert.runModal()
        exit(1)
    }
}
app.run()
