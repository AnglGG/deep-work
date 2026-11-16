import AppKit
import Sessions
@testable import SessionUI

func extensionUIChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] { for width in [420, 560] {
        let clock = Clock(), storage = Storage(), sessions = try makeSessions(storage: storage, clock: clock)
        let screen = try SessionScreen(commands: sessions, reading: sessions, dark: dark, presentationNow: { Date(timeIntervalSince1970: clock.now/1000) })
        screen.frame.size = NSSize(width: width, height: width == 420 ? 520 : 660)
        let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = screen
        // A timer that runs into the next event ends there and offers more time (without one it goes on as overtime).
        try sessionPreparation(for: sessions)!.startPrepared(PreparedSession(minutes: 1, kind: "deep", objective: "Preparar propuesta",
            metadata: CalendarSyncFields([:]), deadline: clock.now + 60000))
        let id = sessions.snapshot().active!.id
        clock.now += 60000; screen.pulse()
        try checks.expect("Timer offers extension after saving", !screen.extensionView.isHidden && sessions.records().first?.id == id && sessions.snapshot().active == nil)
        try capture(screen, root.appendingPathComponent("extension-\(dark)-\(width).png"))
        clock.now += 120000
        screen.extensionWarning = { _ in "Coincide con la siguiente tarea." }
        screen.extensionView.five.performClick(nil)
        try checks.expect("Extension conflict waits for explicit second action", sessions.snapshot().active == nil && !screen.extensionView.warning.stringValue.isEmpty)
        storage.fails = true; screen.extensionView.five.performClick(nil)
        try checks.expect("Extension write error preserves offer and saved work", !screen.extensionView.isHidden && sessions.records().first?.id == id)
        storage.fails = false; screen.extensionView.five.performClick(nil)
        try checks.expect("Extension UI resumes original record without wait time", screen.extensionView.isHidden && sessions.snapshot().active?.id == id && sessions.snapshot().elapsedMs == 60000)
        clock.now += 300000; screen.pulse()
        try checks.expect("The extension reaching its target goes on as overtime", sessions.snapshot().active?.overtimeFromMs == 360000)
        try sessions.finish(); screen.extensionView.done.performClick(nil)
        try checks.expect("Done leaves one completed record", sessions.records().count == 1 && sessions.records()[0].elapsedMs == 360000 && screen.extensionView.isHidden)
        try checks.expect("Extension tests never activate or show windows", !window.isVisible && !NSApp.isActive)
    }}
}
