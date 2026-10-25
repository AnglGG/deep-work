import AppKit
import DesktopComposition
import AppShell
@testable import SessionUI

@MainActor func visibleCalendarLatencyChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let (desktop, _, backend) = try calendarLatencyDesktop(root.appendingPathComponent("state"))
    let panel = LatencyPanel(contentRect: NSRect(x: 24, y: 24, width: 560, height: 660),
        styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.title = "Deep Work · Calendario sintético"; panel.hidesOnDeactivate = false
    panel.contentView = desktop.shell.view; panel.isReleasedWhenClosed = false
    if let screen = NSScreen.main { panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - 584, y: screen.visibleFrame.minY + 24)) }
    let probe = MotionProbe(session: desktop.session)
    defer { probe.stop(); desktop.shell.stop(); panel.orderOut(nil) }
    DispatchQueue.global().asyncAfter(deadline: .now() + 45) { exit(74) }
    desktop.shell.windowVisible = true; desktop.shell.applicationActive = true
    try desktop.start(); panel.orderFrontRegardless()
    var reports: [[String: Any]] = []
    for compact in [false, true] {
        panel.setContentSize(NSSize(width: compact ? 420 : 560, height: compact ? 520 : 660))
        desktop.shell.view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        probe.samples = []; probe.start(panel)
        for title in ["Cronómetro", "Temporizador", "Cronómetro", "Temporizador", "50"] {
            let elapsed = probe.measure(title) { clickLocally(find(title, in: desktop.session)!) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.24))
            try check("Calendar visible \(compact) \(title) stays below quarter-second handler", elapsed < 250)
        }
        let dial = desktop.session.dial
        dial.feedback = { _ in }; dial.reduceMotion = true
        _ = probe.measure("dial") {
            dial.mouseDown(with: ringEvent(.leftMouseDown, 70, dial))
            dial.mouseDragged(with: ringEvent(.leftMouseDragged, 90, dial))
            dial.mouseUp(with: ringEvent(.leftMouseUp, 90, dial))
        }
        try check("Visible Calendar dial persists changed duration", desktop.runtime.sessions.snapshot().configuration.minutes == 60)
        RunLoop.current.run(until: Date().addingTimeInterval(0.24))
        probe.stop()
        reports.append(["compact":compact, "actions":probe.actions, "frames":probe.samples])
        for destination in [ShellDestination.history, .calendar, .session] {
            desktop.shell.navigate(destination)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        desktop.shell.perform(.agenda)
        clickLocally(find("♪ Música      ⌄", in: desktop.shell.view)!)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        desktop.shell.view.closeSound(); desktop.shell.perform(.agenda)
        try check("Calendar visible fixture never activates or becomes key", !NSApp.isActive && !panel.isKeyWindow)
        _ = try captureFixtureWindow(panel, to: root.appendingPathComponent("calendar-workload-\(compact).png"))
    }
    try visibleVideoUXChecks(desktop, panel, root, check)
    try check("Calendar visible workload never writes services", backend.writes == 0)
    try JSONSerialization.data(withJSONObject: reports, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent("calendar-visible-latency.json"))
}
