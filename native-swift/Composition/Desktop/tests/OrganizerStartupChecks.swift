import AppKit
@testable import DesktopComposition
import ActivityDomain
import Sessions
import CalendarDomain

/// Startup work that must stay off the main thread: the Mac usage log and the origins' configuration.
@MainActor func organizerStartupChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let log = OrganizerUsageLog(directory: root.appendingPathComponent("Activity", isDirectory: true))
    var opened = false
    log.onOpen { _ in opened = true }
    try check("The Mac usage log opens on its own queue and is handed to the main thread", spin { opened })
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { _ = log.intervals(Date().addingTimeInterval(-3600), Date()); done.signal() }
    // The main thread stays blocked while waiting: a read that hopped to it would never return.
    try check("Mac usage reads never wait for the main thread", done.wait(timeout: .now() + 5) == .success)

    let probe = ConfigurationProbe()
    let fixture = try OrganizerFixture(root.appendingPathComponent("configured"), configured: probe)
    try check("Before start the origins say they are loading", fixture.organizer.services.origins.first?.off == "cargando configuración…")
    try check("Configured fixture starts", try fixture.start())
    try check("organizer.json and the keychain are read off the main thread at start, then the engine uses their origins",
        probe.onMain == false && fixture.organizer.services.origins.first?.name == "Todoist" && fixture.organizer.services.createIn?.label == "Todoist"
            && fixture.organizer.tasks.items.contains { $0.originID == "t1" })
    try check("Startup fixtures stay hidden", !fixture.window.window.isVisible && !NSApp.isActive)
}

/// Worked time and iPhone attribution of an active session come from its effective segments, not its whole span.
@MainActor func organizerWorkedChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let probe = try OrganizerFixture(root)
    let fixture = try OrganizerFixture(root.appendingPathComponent("paused"), usage: [UsageInterval(device: .iphone, bundleID: "com.burbn.instagram",
        appName: "Instagram", start: probe.at(9, 25), end: probe.at(9, 35))])
    try check("Worked fixture starts", try fixture.start())
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    setClock(fixture.at(9))
    try fixture.runtime.commands.configure(SessionConfiguration(minutes: 60, mode: "timer", kind: "deep"))
    try fixture.runtime.commands.start(objective: "Informe")
    setClock(fixture.at(9, 20)); try fixture.runtime.commands.pause()
    setClock(fixture.at(9, 40)); try fixture.runtime.commands.resume()
    setClock(fixture.at(10))
    let reading = fixture.organizer.read(DateInterval(start: fixture.today, duration: 86400))
    let item = OrganizerPlan.items(reading, now: fixture.at(10)).first { $0.kind == .session }
    try check("An active session counts only its worked segments; iPhone use during a pause is not its own",
        item.map { $0.realMinutes == 40 && $0.iPhoneMinutes == 0 } ?? false)
    // Paused at 10:00 and still paused at 10:30: the drawn session stops where the work stopped.
    try fixture.runtime.commands.pause(); setClock(fixture.at(10, 30))
    let paused = OrganizerPlan.items(fixture.organizer.read(DateInterval(start: fixture.today, duration: 86400)), now: fixture.at(10, 30))
        .first { $0.kind == .session }
    try check("A paused session's span ends at its last worked moment, not now",
        paused.map { $0.end == fixture.at(10) && $0.realMinutes == 40 } ?? false)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    let finished = OrganizerPlan.items(fixture.organizer.read(DateInterval(start: fixture.today, duration: 86400)), now: fixture.at(10, 30))
        .first { $0.kind == .session }
    try check("A session finished after a pause ends at its last worked moment, not when it was finished",
        finished.map { $0.end == fixture.at(10) && $0.realMinutes == 40 } ?? false)

    // Work registered afterwards is the hours Ángel declared: no phone use or distraction guessed into it.
    let manual = try OrganizerFixture(root.appendingPathComponent("manual"), usage: [UsageInterval(device: .iphone, bundleID: "com.burbn.instagram",
        appName: "Instagram", start: probe.at(11, 10), end: probe.at(11, 20))])
    try check("Manual fixture starts", try manual.start())
    manual.clock.now = manual.at(12).timeIntervalSince1970 * 1000
    _ = try manual.runtime.history.register(ManualWork(id: UUID().uuidString, start: CalendarDates.text(manual.at(11)),
        end: CalendarDates.text(manual.at(11, 45)), kind: "deep", objective: "Investigación", elapsedMs: 2700000))
    let declared = OrganizerPlan.items(manual.organizer.read(DateInterval(start: manual.today, duration: 86400)), now: manual.at(12))
        .first { $0.kind == .session }
    try check("Registered work keeps its declared minutes with no iPhone hatching or distraction",
        declared.map { $0.realMinutes == 45 && $0.iPhone.isEmpty && $0.iPhoneMinutes == 0 && $0.distraction.isEmpty } ?? false)
}
