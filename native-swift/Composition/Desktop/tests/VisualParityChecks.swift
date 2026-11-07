import AppKit
import NativeApp
import Sessions
import AppShell
import DesktopComposition
import CalendarDomain
@testable import SessionUI
@testable import CalendarUI

@MainActor func parityChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for width in [560, 420] { for dark in [false, true] {
        let name = "\(dark ? "dark" : "light")-\(width)"
        let clock = Clock(), service = CalendarServiceFake(), engine = Engine()
        clock.now = 1792878609000
        let directory = root.appendingPathComponent(name)
        try seedReferenceHistory(directory)
        let runtime = try NativeRuntime(directory: directory, clock: clock, service: service)
        try runtime.commands.configure(SessionConfiguration(minutes: 37, kind: "shallow"))
        let app = try DesktopApplication(runtime: runtime, clock: clock, engine: engine,
            factories: ShellAdapterFactories(pulse: { Pulse() }))
        let window = ShellWindowController(host: app.shell, size: NSSize(width: width, height: width == 560 ? 660 : 520))
        try app.start(); app.shell.chooseAppearance(dark ? .dark : .light)
        app.session.dial.feedback = { _ in } // no physical feedback, even if verification is interrupted
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-ready.png"))
        // The main window draws in Display P3: each tab, seen in sRGB, must look as it does in an sRGB window (every
        // colour is named, so only the backing store changes), not merely be close in one place.
        var colourShift: [String: Int] = [:]
        for destination in ShellDestination.allCases {
            app.shell.navigate(destination)
            let inP3 = srgbPixels(app.shell.view)
            window.window.colorSpace = .sRGB
            let inSRGB = srgbPixels(app.shell.view)
            window.window.colorSpace = .displayP3
            colourShift["\(destination)"] = zip(inP3, inSRGB).map { abs(Int($0) - Int($1)) }.max() ?? 255
        }
        app.shell.navigate(.session)
        try check(name + " every tab looks the same in the Display P3 main window as in sRGB (max channel shift \(colourShift.sorted { $0.key < $1.key }))",
            colourShift.count == 3 && colourShift.values.allSatisfy { $0 <= 3 })
        app.shell.navigate(.history)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-history-reference.png"))
        app.shell.navigate(.session)
        let dialFrame = app.session.dial.frame
        window.window.makeFirstResponder(app.session.dial)
        app.session.dial.keyDown(with: localKey("\u{f700}", window.window))
        try check(name + " hosted dial keyboard reaches real settings", runtime.sessions.snapshot().configuration.minutes == 42)
        app.session.dial.keyDown(with: localKey("\r", window.window))
        app.session.dial.editor.stringValue = "0"
        _ = app.session.dial.control(app.session.dial.editor, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        try check(name + " invalid duration closes and preserves value with notice", app.session.dial.editor.isHidden && runtime.sessions.snapshot().configuration.minutes == 42 && !app.session.message.isEmpty)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-duration-error.png"))
        app.session.selectDuration(minutes: 37)
        find("Empezar    ⌘ ↵", in: app.session)!.performClick(nil)
        app.session.layoutSubtreeIfNeeded()
        try check(name + " active composition preserves dial scale and visible actions", app.session.dial.frame.size == dialFrame.size
            && app.session.bounds.contains(app.session.dial.frame)
            && app.session.buttons["pause"]!.frame.minY >= app.session.dial.frame.maxY)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-running.png"))
        clock.now += 65000; find("Terminar", in: app.session)!.performClick(nil)
        find("Editar sesión", in: app.session)!.performClick(nil)
        app.session.note.stringValue = "Nota guardada desde la composición"
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-note.png"))
        app.session.buttons["save-note"]!.performClick(nil)
        try check(name + " composed note handler commits to actual record", runtime.sessions.records().first?.result == "Nota guardada desde la composición")
        app.shell.navigate(.history)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-history.png"))
        try stopwatchParity(app, clock, root, name, check)
        try pairedReference(app, runtime, service, engine, clock, root, name, check)
        try preparedParity(app, runtime, service, window, clock, root, name, check)
        app.shell.perform(.finish)
        find("♪ Música      ⌄", in: app.shell.view)!.performClick(nil)
        try check(name + " one Music button in real composition", descendants(app.shell.view).compactMap { $0 as? NSButton }.filter { $0.title == "♪ Música      ⌄" }.count == 1)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-sound.png"))
        engine.fails = true
        do { try app.sound.choose(.music); try app.sound.toggle() } catch { app.sound.report(error) }
        try check(name + " sound failure is retained in composed presentation", !app.sound.snapshot.message.isEmpty)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-sound-error.png"))
        engine.fails = false; app.soundPanel.cancelOperation(nil)
        try check(name + " sound Escape restores shell focus without visible window", !app.shell.view.soundPresented && window.window.firstResponder === find("♪ Música      ⌄", in: app.shell.view) && !window.window.isVisible && !NSApp.isActive)
        app.shell.stop()
    }}
}
