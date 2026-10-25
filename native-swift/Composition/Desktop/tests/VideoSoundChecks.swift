import AppKit
import DesktopComposition
import NativeApp
import AppShell
@testable import SoundUI

@MainActor func videoSoundChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    for width in [560, 490, 420] { for dark in [false, true] {
        let name = "\(dark ? "dark" : "light")-\(width)", clock = Clock()
        let runtime = try NativeRuntime(directory: root.appendingPathComponent(name), clock: clock, service: CalendarServiceFake())
        let app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { Pulse() }))
        let host = ShellWindowController(host: app.shell, size: NSSize(width: width, height: width == 560 ? 660 : width == 490 ? 590 : 520))
        defer { app.shell.stop() }
        try app.start(); app.shell.chooseAppearance(dark ? .dark : .light)
        find("♪ Música      ⌄", in: app.shell.view)!.performClick(nil)
        let panel = app.soundPanel
        panel.choices[4].performClick(nil)
        panel.editor.stringValue = (0..<12).map { "https://youtube.com/playlist?list=PL194512test\($0)" }.joined(separator: "\n")
        panel.add.performClick(nil)
        app.shell.view.layoutSubtreeIfNeeded()
        let offset = NSPoint(x: 0, y: 70)
        panel.scroll.contentView.scroll(to: offset)
        func clickPoint(_ point: NSPoint) {
            let location = panel.content.convert(point, to: nil)
            let hit = app.shell.view.hitTest(app.shell.view.superview!.convert(location, from: nil))
            let down = NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 1,
                windowNumber: host.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            hit?.mouseDown(with: down)
            hit?.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: location, modifierFlags: [], timestamp: 1.1,
                windowNumber: host.window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!)
        }
        for point in [NSPoint(x: 3, y: 3), NSPoint(x: panel.content.bounds.width - 3, y: 100)] {
            clickPoint(point)
            try check(name + " sound interior padding never dismisses", app.shell.view.soundPresented)
        }
        panel.refresh(); app.shell.view.layoutSubtreeIfNeeded()
        try check(name + " sound refresh retains library scroll", panel.scroll.contentView.bounds.origin == offset)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-sound-library.png"))
        clickPoint(NSPoint(x: -12, y: 30))
        try check(name + " outside click dismisses and restores Music focus", !app.shell.view.soundPresented
            && host.window.firstResponder === find("♪ Música      ⌄", in: app.shell.view))
        find("♪ Música      ⌄", in: app.shell.view)!.performClick(nil)
        panel.cancelOperation(nil)
        try check(name + " Escape dismisses sound", !app.shell.view.soundPresented)
        try check(name + " sound fixture stays hidden and inactive", !host.window.isVisible && !NSApp.isActive)
    }}
}
