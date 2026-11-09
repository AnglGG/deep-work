import AppKit
@testable import DesktopComposition
import PlannerUI
import TasksDomain
import ActivityDomain

/// Changing the planner's range with a real-sized load: 100 sessions, 150 tasks, 80 blocks and ten days of iPhone use
/// (≈750 a day, as Ángel's activity file). Before 09/11/2026 «Semana» took 1.9–3.3 s on the main thread.
@MainActor func organizerSwitchingChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let directory = root.appendingPathComponent("load")
    try seedLatency(directory.appendingPathComponent("state"), count: 100)
    let base = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: Clock().now / 1000))
    let tasks = (0..<150).map { i in
        TaskItem(origin: .todoist, originID: "t\(i)", title: "Tarea \(i)", project: ["Universidad", "CutMax", "Personal"][i % 3],
                 due: i % 5 == 0 ? nil : TaskDue(date: OrganizerFixture.day(base, i % 9 - 3)), estimateMinutes: [15, 30, 60][i % 3], version: "v1")
    }
    let usage = (0..<7500).map { i -> UsageInterval in
        let start = base.addingTimeInterval(Double(-9 + i / 750) * 86400 + 8 * 3600 + Double(i % 750) * 60)
        return UsageInterval(device: .iphone, bundleID: "app.\(i % 30)", start: start, end: start.addingTimeInterval(Double(20 + i % 70)))
    }
    let fixture = try OrganizerFixture(directory, tasks: tasks, usage: usage)
    try check("Switching fixture starts", try fixture.start())
    defer { fixture.app.shell.stop() }
    fixture.service.events = (0..<80).map { i in
        let start = Calendar.current.date(bySettingHour: 8 + i % 11, minute: 0, second: 0,
            of: Calendar.current.date(byAdding: .day, value: i % 10 - 4, to: base)!)!
        return fixture.event("Bloque \(i)", start, start.addingTimeInterval(2700))
    }
    let organizer = fixture.organizer, planner = organizer.screen.planner
    fixture.app.shell.view.frame.size = NSSize(width: 1440, height: 900)
    fixture.app.shell.navigate(.calendar)
    organizer.render()
    _ = spin(timeout: 2) { !organizer.refreshing }

    // The indexed clip gives the same intervals, in the same order, as clipping every interval.
    let phone = organizer.reading.usage.filter { $0.device == .iphone }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
    let index = OrganizerPlan.IntervalIndex(phone)
    let ranges = (0..<200).map { i in DateInterval(start: base.addingTimeInterval(Double(i * 997 % 86400) - 3600), duration: Double(i % 7) * 900) }
    try check("Indexed iPhone clip matches the full clip", ranges.allSatisfy { index.clip($0) == OrganizerPlan.clip(phone, $0) })

    // Best of three attempts, each from the same starting range: a busy machine can stall one attempt, while the
    // regression this guards against took seconds on every attempt.
    var slowest = 0.0
    let steps: [(String, () -> Void, () -> Void)] = [
        ("Semana", { planner.select(.threeDays) }, { planner.select(.week) }),
        ("Semana ›", { planner.select(.week); planner.goToToday() }, { planner.step(1) }),
        ("Semana ‹", { planner.select(.week); planner.goToToday(); planner.step(1) }, { planner.step(-1) }),
        ("Día", { planner.select(.week) }, { planner.select(.day) }),
        ("3 días", { planner.select(.day) }, { planner.select(.threeDays) })]
    for (name, prepare, action) in steps {
        var best = Double.infinity
        for _ in 0..<3 {
            prepare(); _ = spin(timeout: 0.05) { false } // the usage of the prepared range arrives and renders again
            let start = ProcessInfo.processInfo.systemUptime
            action()
            best = min(best, ProcessInfo.processInfo.systemUptime - start)
            _ = spin(timeout: 0.05) { false }
        }
        slowest = max(slowest, best)
        try check("\(name) answers within 250 ms with a real-sized load (best of 3: \(Int(best * 1000)) ms)", best < 0.25)
    }
    planner.select(.week); _ = spin(timeout: 0.05) { false }
    let range = organizer.visibleRange(), now = organizer.now()
    let reading = organizer.read(range)
    let shared = OrganizerPlan.figures(reading, range: range, now: now, completed: 0, planned: OrganizerPlan.items(reading, now: now))
    try check("Week figures from the render's items equal figures read again",
        shared == OrganizerPlan.figures(reading, range: range, now: now, completed: 0) && shared.deepPlanned > 0)
    try check("Switching fixture never presents or activates", !fixture.window.window.isVisible && !NSApp.isActive && slowest > 0)
}
