import AppKit
@testable import DesktopComposition
import CalendarDomain
@testable import AppShell

/// CPU of one minute of a running session with the organizer on screen and the app frontmost (the shell's 1 s pulse),
/// laid out and drawn into the window's backing store as AppKit does, never ordered on screen. Writes `energy.json`;
/// `--energy-only` runs only this, so a change can be measured before and after with the same scenario.
@MainActor func organizerEnergyChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root)
    // A day like Ángel's: meetings and deep blocks over the three visible days, two sessions already done today.
    var events: [CalendarEvent] = []
    for day in 0..<3 {
        let base = Calendar.current.date(byAdding: .day, value: day, to: fixture.today)!
        func at(_ hour: Int, _ minute: Int = 0) -> Date { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: base)! }
        events += [fixture.event("Daily — Cutmax", at(9, 30), at(9, 45), url: "https://meet.google.com/x", guests: true),
                   fixture.event("Sistema ideación de vídeos", at(10), at(12, 30)),
                   fixture.event("Continuar con budky", at(12, 45), at(13, 15)),
                   fixture.event("Blockchain", at(15, 30), at(17, 15)),
                   fixture.event("Daily 2 updates", at(18, 30), at(18, 45), url: "https://meet.google.com/y", guests: true)]
    }
    fixture.service.events = events
    try check("Energy fixture starts", try fixture.start())
    let shell: ShellHost = fixture.app.shell, window = fixture.window.window
    shell.navigate(.calendar)
    window.setContentSize(NSSize(width: 1440, height: 900))
    window.layoutIfNeeded(); window.displayIfNeeded()
    try fixture.finishedSession(from: events[1], fixture.at(10, 2), fixture.at(10, 50))
    fixture.clock.now = fixture.at(11, 5).timeIntervalSince1970 * 1000
    try fixture.runtime.commands.startPrepared(fixture.runtime.calendar.preparedSession(events[1], fromSchedule: true))
    shell.windowVisible = true; shell.applicationActive = true
    fixture.organizer.render(); window.layoutIfNeeded(); window.displayIfNeeded()
    try check("Energy session runs", fixture.runtime.sessions.snapshot().active?.phase == "running")

    func cpu() -> Double {
        var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }
    var renders = 0
    // Warm-up minute (caches, fonts), then the measured one.
    var results: [[String: Any]] = []
    for pass in ["warm-up", "measured"] {
        let beganCPU = cpu(), began = ProcessInfo.processInfo.systemUptime
        for _ in 0..<60 {
            fixture.clock.now += 1000
            shell.pulse()
            window.layoutIfNeeded(); window.displayIfNeeded()
            RunLoop.main.run(until: Date())
            renders += 1
        }
        results.append(["pass": pass, "pulses": 60, "cpuSeconds": cpu() - beganCPU,
                        "wallSeconds": ProcessInfo.processInfo.systemUptime - began])
    }
    let measured = results[1]["cpuSeconds"] as! Double
    let report: [String: Any] = ["scenario": "running deep session, organizer 3 days 1440x900, window visible and app active, 60 pulses of 1 s",
                                 "passes": results, "cpuMsPerPulse": measured / 60 * 1000, "cpuPercentOfOneCore": measured / 60 * 100]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("energy.json"))
    print("energy:", String(format: "%.2f ms/pulse, %.2f %% of one core", measured / 60 * 1000, measured / 60 * 100))
    try check("Energy minute measured", renders == 120)
    // The pulse renders the planner again only when the minute changes; a real change still renders at once.
    let planner = fixture.organizer.screen.planner
    let minute = (fixture.clock.now / 60000).rounded(.down) * 60000
    fixture.clock.now = minute + 5000; fixture.organizer.render()
    let shown = planner.state.now
    // (The pulse itself also checkpoints the session every 15 s, a real change that renders; the tick alone does not.)
    fixture.clock.now = minute + 40000; fixture.organizer.renderIfMinuteChanged()
    try check("Pulse within a minute keeps the planner", planner.state.now == shown)
    fixture.clock.now = minute + 61000; shell.pulse()
    try check("Pulse in a new minute renders the planner", planner.state.now == Date(timeIntervalSince1970: (minute + 61000) / 1000))
    fixture.clock.now = minute + 62000; fixture.organizer.render()
    try check("A direct render is never skipped", planner.state.now == Date(timeIntervalSince1970: (minute + 62000) / 1000))
    try fixture.runtime.commands.finish()
}
