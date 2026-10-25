import AppKit
import DesktopComposition

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Deep Work", isDirectory: true)
let resources = Bundle.main.resourceURL!
var launch: DesktopLaunch?
MainActor.assumeIsolated {
    do {
        launch = try DesktopProduction.launch(directory: directory, resources: resources, defaults: .standard)
        app.delegate = launch
    } catch {
        // Startup error is visible and recoverable; no alternate document or UI engine.
        let alert = NSAlert(); alert.messageText = "No se pudo abrir Deep Work"
        alert.informativeText = error.localizedDescription; alert.runModal()
        exit(1)
    }
}
app.run()
