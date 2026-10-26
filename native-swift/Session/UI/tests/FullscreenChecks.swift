import AppKit
import Sessions
@testable import SessionUI

// Exercises the native layout signal without entering a visible Space.
final class FullscreenFixtureWindow: NSWindow {
    var fullscreenFixture = false
    override var styleMask: NSWindow.StyleMask {
        get { fullscreenFixture ? super.styleMask.union(.fullScreen) : super.styleMask }
        set { super.styleMask = newValue }
    }
}
func fullscreenChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] { for mode in ["timer", "stopwatch"] {
        let name = "fullscreen-\(dark ? "dark" : "light")-\(mode)"
        let clock = FixtureClock()
        let sessions = try makeSessions(storage: try fixtureStore(root.appendingPathComponent(name)), clock: clock)
        let screen = try SessionScreen(commands: sessions, reading: sessions, dark: dark)
        let window = FullscreenFixtureWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = screen
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        screen.configure(minutes: 50, mode: mode)
        screen.setObjective("Preparar la siguiente sesión de trabajo")
        screen.layoutSubtreeIfNeeded()
        screen.buttons["start"]!.performClick(nil); clock.advance(12); screen.refresh()
        window.setContentSize(NSSize(width: 1440, height: 900))
        screen.layoutSubtreeIfNeeded()
        try checks.expect(name + " wide window alone is not immersive", screen.dial.frame.width == 300)
        window.fullscreenFixture = true
        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: window)
        screen.layoutSubtreeIfNeeded()
        try checks.expect(name + " active dial grows with fullscreen", screen.dial.frame.width == 520)
        try checks.expect(name + " pause remains visible below clock", !screen.buttons["pause"]!.isHidden
            && screen.buttons["pause"]!.frame.minY >= screen.dial.frame.maxY
            && screen.buttons["finish"]!.frame.maxY < screen.bounds.height - 56)
        try snapshot(screen, root.appendingPathComponent(name + "-running.png"))
        try checks.expect(name + " Metal resolution follows displayed dial", screen.dial.graphics.size >= Int(screen.dial.bounds.width * window.backingScaleFactor))
        let activeID = sessions.snapshot().active?.id
        screen.buttons["pause"]!.performClick(nil)
        try snapshot(screen, root.appendingPathComponent(name + "-paused.png"))
        window.fullscreenFixture = false
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        window.setContentSize(NSSize(width: 420, height: 520)); screen.layoutSubtreeIfNeeded()
        try checks.expect(name + " paused session adapts back to compact", screen.dial.frame.width == 244
            && sessions.snapshot().active?.id == activeID && sessions.snapshot().active?.phase == "paused")
        try snapshot(screen, root.appendingPathComponent(name + "-compact.png"))
        screen.buttons["finish"]!.performClick(nil)
        window.fullscreenFixture = true; window.setContentSize(NSSize(width: 1440, height: 900))
        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: window)
        screen.layoutSubtreeIfNeeded()
        try snapshot(screen, root.appendingPathComponent(name + "-ready.png"))
        if mode == "timer" {
            screen.dial.edit()
            try checks.expect(name + " duration editor scales inside dial", screen.dial.editor.frame.height > 54
                && screen.dial.bounds.contains(screen.dial.editor.frame))
            screen.dial.editor.stringValue = "37"; screen.dial.finishEditing(restoreFocus: true)
            try checks.expect(name + " fullscreen exact duration persists", sessions.snapshot().configuration.minutes == 37)
        }
        try checks.expect(name + " completion persisted once", sessions.records().count == 1)
        try checks.expect(name + " hidden fixture never activates", !window.isVisible && !NSApp.isActive)
    }}
}
