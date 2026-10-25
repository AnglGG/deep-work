import AppKit
import Sessions
import Infrastructure
@testable import AppShell

final class FooterFixtureView: NSView { override var isFlipped: Bool { true } }
func footerChecks(_ root: URL, _ checks: Checks) throws {
    for height: CGFloat in [660, 520] {
        let width: CGFloat = height == 660 ? 560 : 420
        let directory = root.appendingPathComponent("footer-\(Int(height))"); try seed(directory)
        let clock = Clock(), owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: clock)
        let session = FooterFixtureView(), history = FooterFixtureView()
        var savedActions = 0, starts = 0, undo = 0
        var completionPresented = true
        let saved = ShellButton("Editar") { savedActions += 1 }
        let start = ShellButton("Empezar") { starts += 1 }
        let editor = NSTextView(frame: NSRect(x: 24, y: 80, width: 180, height: 40))
        session.addSubview(saved); session.addSubview(start); session.addSubview(editor)
        let host = try ShellHost(commands: owner, reading: owner, clock: clock,
            appearance: makeShellAppearanceStorage(directory: directory),
            slots: ShellSlots(session: ShellContent(view: session, needsPulse: { completionPresented }), history: ShellContent(view: history),
                calendar: ShellContent(view: NSView()), sound: ShellContent(view: NSView())),
            factories: ShellAdapterFactories(pulse: { Pulse() }))
        let window = ShellWindowController(host: host, size: NSSize(width: width, height: height))
        host.view.frame.size = NSSize(width: width, height: height)
        saved.frame = NSRect(x: width - 100, y: height - 32, width: 76, height: 28)
        start.frame = NSRect(x: 100, y: height - 130, width: width - 200, height: 42)
        host.view.layoutSubtreeIfNeeded()
        func hit(_ point: NSPoint) -> NSView? { host.view.hitTest(host.view.convert(point, to: host.view.superview)) }
        let reserved = NSRect(x: 0, y: height - 32, width: width, height: 32)
        try checks.expect("Footer music geometry and start separation \(Int(height))", host.view.music.frame.minY == height - (height == 520 ? 67 : 73) && host.view.music.frame.height == 34 && !host.view.music.frame.intersects(reserved) && !host.view.music.frame.intersects(start.frame))
        let savedPoint = NSPoint(x: saved.frame.midX, y: saved.frame.midY)
        try checks.expect("Session footer receives hit testing \(Int(height))", hit(savedPoint) === saved && host.view.notice.isHidden)
        saved.performClick(nil); start.performClick(nil)
        try checks.expect("Injected session footer and start actions operate", savedActions == 1 && starts == 1)
        _ = window.window.makeFirstResponder(editor)
        try checks.expect("Hidden local editor accepts focus", window.window.firstResponder === editor)
        host.navigate(.history); host.view.layoutSubtreeIfNeeded()
        try checks.expect("Switching tabs releases hidden responder and hit targets", window.window.firstResponder !== editor && hit(savedPoint) !== saved && session.isHidden && !history.isHidden)
        host.navigate(.session); host.offerUndo("Cambio guardado") { undo += 1 }; host.view.layoutSubtreeIfNeeded()
        try checks.expect("Shell notice never occupies session completion band", host.view.music.isHidden && !host.view.notice.frame.intersects(reserved) && !host.view.undoButton.frame.intersects(reserved))
        host.view.undoButton.performClick(nil); host.view.layoutSubtreeIfNeeded()
        try checks.expect("Shell undo clears its row and restores Music", undo == 1 && host.view.notice.isHidden && !host.view.music.isHidden)
        host.view.sessionOverlayPresented = true; host.view.layoutSubtreeIfNeeded()
        try checks.expect("Explicit session overlay excludes Music from hit testing", host.view.music.isHidden && hit(NSPoint(x: host.view.music.frame.midX, y: host.view.music.frame.midY)) !== host.view.music)
        host.navigate(.history); host.view.layoutSubtreeIfNeeded()
        try checks.expect("Session overlay does not hide Music in other tabs", !host.view.music.isHidden)
        completionPresented = false; saved.isHidden = true; host.refresh(); host.view.layoutSubtreeIfNeeded()
        try checks.expect("No completion restores legacy lower Music band", host.view.music.frame.minY == height - (height == 520 ? 35 : 41) && !host.view.music.frame.intersects(start.frame))
        try checks.expect("Footer checks remain hidden and inactive", !window.window.isVisible && !NSApp.isActive)
    }
}
