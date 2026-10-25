import AppKit
import DesktopComposition
import NativeApp
import AppShell
@testable import SoundUI

/// Composed hosting of the Sound panel: anchored to its trigger and minimal in Silence.
@MainActor func soundHostingChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var results: [(String, Bool)] = []
    for (width, height) in [(560, 660), (490, 590), (420, 520)] { for dark in [false, true] {
        let name = "\(dark ? "dark" : "light")-\(width)", clock = Clock()
        let runtime = try NativeRuntime(directory: root.appendingPathComponent(name), clock: clock, service: CalendarServiceFake())
        let app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { Pulse() }))
        let host = ShellWindowController(host: app.shell, size: NSSize(width: width, height: height))
        defer { app.shell.stop() }
        try app.start(); app.shell.chooseAppearance(dark ? .dark : .light)
        let music = find("♪ Música      ⌄", in: app.shell.view)!
        music.performClick(nil)
        let panel = app.soundPanel
        for (index, source) in [(0, "noise"), (3, "music")] {
            panel.choices[index].performClick(nil)
            app.shell.view.layoutSubtreeIfNeeded()
            try snapshot(app.shell.view, root.appendingPathComponent("\(name)-\(source).png"))
        }
        panel.choices[5].performClick(nil)
        app.shell.view.layoutSubtreeIfNeeded()
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-silence.png"))
        let body: [NSView] = [panel.current, panel.playbackState, panel.volume, panel.volumeLabel, panel.play]
        results.append((name + " Silence shows only the source selector", body.allSatisfy { $0.isHidden }))
        let shell = app.shell.view
        let frame = panel.viewport.frame
        results.append((name + " Silence panel is compact", frame.height <= 80))
        results.append((name + " panel is anchored above its Música trigger", abs(frame.maxY - music.frame.minY) <= 16))
        results.append((name + " panel is centered over its trigger", abs(frame.midX - music.frame.midX) <= 1))
        results.append((name + " panel stays out of header and navigation", frame.minY >= (shell.bounds.height <= 580 ? 36 : 52) + 8))
        panel.choices[4].performClick(nil)
        shell.layoutSubtreeIfNeeded()
        results.append((name + " tallest source is bounded below the header", panel.viewport.frame.minY >= (shell.bounds.height <= 580 ? 36 : 52) + 8))
        results.append((name + " sound diagnostic stays hidden", !host.window.isVisible && !NSApp.isActive))
    }}
    for (name, passed) in results { try check(name, passed) }
}
