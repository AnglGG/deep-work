import AppKit
import DesktopComposition
import AppShell
import CalendarDomain
@testable import SessionUI

@MainActor func calendarLatencyChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let (desktop, _, backend) = try calendarLatencyDesktop(root.appendingPathComponent("state"))
    let host = ShellWindowController(host: desktop.shell)
    defer { desktop.shell.stop() }
    try desktop.start(); desktop.shell.view.layoutSubtreeIfNeeded()
    var samples: [[String: Any]] = []
    defer {
        try? JSONSerialization.data(withJSONObject: samples, options: [.prettyPrinted, .sortedKeys])
            .write(to: root.appendingPathComponent("calendar-latency.json"))
    }
    func measure(_ name: String, _ action: () -> Void) throws {
        let start = ProcessInfo.processInfo.systemUptime
        action()
        let handler = ProcessInfo.processInfo.systemUptime
        desktop.shell.view.layoutSubtreeIfNeeded()
        let end = ProcessInfo.processInfo.systemUptime
        samples.append(["name": name, "handlerMs": (handler-start)*1000, "throughLayoutMs": (end-start)*1000])
        try check("Calendar workload \(name) has no quarter-second input/layout stall", end-start < 0.25)
    }
    // A new window paints on the next Core Animation flush. Unflushed, the first click's tracking loop did it, so
    // «stopwatch» measured the first paint of this window and of hidden windows earlier checks left pending.
    // The paint keeps its own sample and the one-second stall watchdog of the other latency checks.
    let paint = ProcessInfo.processInfo.systemUptime
    CATransaction.flush()
    let painted = ProcessInfo.processInfo.systemUptime - paint
    samples.append(["name": "first-display", "handlerMs": painted * 1000, "throughLayoutMs": painted * 1000])
    try check("Calendar workload first display has no one-second stall", painted < 1)
    for mode in ["stopwatch", "timer", "stopwatch", "timer"] {
        try measure(mode) { clickLocally(find(mode == "timer" ? "Temporizador" : "Cronómetro", in: desktop.session)!) }
        try check("Calendar workload commits \(mode)", desktop.runtime.sessions.snapshot().configuration.mode == mode)
        try check("Calendar workload keeps inactive calendar hidden", desktop.calendar.isHiddenOrHasHiddenAncestor)
    }
    try measure("duration") { clickLocally(find("50", in: desktop.session)!) }
    try check("Calendar workload duration persists 50 minutes", desktop.runtime.sessions.snapshot().configuration.minutes == 50)
    let dial = desktop.session.dial
    dial.feedback = { _ in }; dial.reduceMotion = true
    try measure("dial") {
        dial.mouseDown(with: ringEvent(.leftMouseDown, 70, dial))
        dial.mouseDragged(with: ringEvent(.leftMouseDragged, 90, dial))
        dial.mouseUp(with: ringEvent(.leftMouseUp, 90, dial))
    }
    try check("Calendar workload dial commits a changed duration", desktop.runtime.sessions.snapshot().configuration.minutes == 60)
    try measure("agenda") { desktop.shell.perform(.agenda) }
    try measure("music") { clickLocally(find("♪ Música      ⌄", in: desktop.shell.view)!) }
    try check("Calendar workload music panel opens", desktop.shell.view.soundPresented)
    desktop.shell.view.closeSound()
    for destination in [ShellDestination.history, .calendar, .session] {
        try measure("navigate-\(destination)") { desktop.shell.navigate(destination) }
    }
    var event = backend.events[0]
    let original = event.start
    event.start = CalendarDates.text(CalendarDates.parse(event.start)!.addingTimeInterval(60))
    backend.events[0] = event; backend.onChange()
    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    try check("Real adapter change notification refreshes changed timestamp", desktop.runtime.calendar.upcoming.events.contains { $0.eventID == event.eventID && $0.start == event.start && $0.start != original })
    try check("Calendar workload performed reads without service writes", backend.reads > 0 && backend.writes == 0)
    try check("Calendar workload leaves no false journal effects", try desktop.runtime.document.pendingSessionEffects().isEmpty)
    try check("Calendar workload preserves isolated hidden host", !host.window.isVisible && !NSApp.isActive)
}
