import AppKit
@testable import DesktopComposition
import Sessions
import CalendarDomain
import TasksDomain
@testable import TasksUI

/// Startup work that must stay off the main thread: the origins' configuration.
@MainActor func organizerStartupChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let probe = ConfigurationProbe()
    let fixture = try OrganizerFixture(root.appendingPathComponent("configured"), configured: probe)
    try check("Before start the origins say they are loading", fixture.organizer.services.origins == nil && fixture.organizer.screen.detail.contains("cargando configuración…"))
    try check("Configured fixture starts", try fixture.start())
    try check("organizer.json and the keychain are read off the main thread at start, then the engine uses their origins",
        probe.onMain == false && fixture.organizer.services.origins?.first?.name == "Todoist" && fixture.organizer.services.createIn?.label == "Todoist"
            && fixture.organizer.tasks.items.contains { $0.originID == "t1" })
    try check("Startup fixtures stay hidden", !fixture.window.window.isVisible && !NSApp.isActive)
    try organizerFirstFrameChecks(root, check)
}

/// What the window says before the keychain and the network have answered.
@MainActor func organizerFirstFrameChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    func words(_ fixture: OrganizerFixture) -> String? {
        fixture.app.shell.view.frame.size = NSSize(width: 1200, height: 800); fixture.app.shell.view.layoutSubtreeIfNeeded()
        return fixture.organizer.screen.column.document.empty
    }
    let folder = root.appendingPathComponent("first-frame"), keychain = ConfigurationProbe(locked: true)
    let first = try OrganizerFixture(folder, configured: keychain)
    first.source.failPull = true
    try check("First frame of a new Mac: neither «Nada pendiente» nor «Conecta Todoist» while nothing was read", words(first) == nil)
    try first.app.start()
    try check("…nor once open, with the keychain still locked", words(first) == nil && first.organizer.tasks.list == .unread)
    keychain.open()
    try check("…and with no connection it says so, not that nothing is pending", spin { first.organizer.tasks.refreshedAt != nil && !first.organizer.refreshing }
        && words(first) == "No se han podido leer tus tareas")
    first.source.failPull = false
    Task { @MainActor in await first.organizer.refresh() }
    try check("The tasks arrive", spin { first.organizer.screen.column.items.count == 5 })

    let locked = ConfigurationProbe(locked: true), second = try OrganizerFixture(folder, configured: locked)
    try second.app.start()
    try check("The next launch shows the saved tasks in its first frame, before the keychain answers", words(second) == nil
        && second.organizer.screen.column.rows.count == 5 && locked.onMain == nil)
    second.organizer.complete(second.taskID("t1"))
    let kept = TaskStore(directory: second.directory)
    try check("A task completed that early is on disk with the keychain still locked, and nothing is refused", spin { (try? kept.load()) != nil && kept.units.count == 1 }
        && kept.units[0].status.isPending && locked.onMain == nil)
    locked.open()
    try check("…and goes out when the origins are known", spin { second.source.writes.contains { $0.originID == "t1" && $0.change == .complete } })
}

/// Worked time of an active session comes from its effective segments, not its whole span.
@MainActor func organizerWorkedChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root.appendingPathComponent("paused"))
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
    try check("An active session counts only its worked segments",
        item.map { $0.realMinutes == 40 } ?? false)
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

    // Work registered afterwards is the hours Ángel declared.
    let manual = try OrganizerFixture(root.appendingPathComponent("manual"))
    try check("Manual fixture starts", try manual.start())
    manual.clock.now = manual.at(12).timeIntervalSince1970 * 1000
    _ = try manual.runtime.history.register(ManualWork(id: UUID().uuidString, start: CalendarDates.text(manual.at(11)),
        end: CalendarDates.text(manual.at(11, 45)), kind: "deep", objective: "Investigación", elapsedMs: 2700000))
    let declared = OrganizerPlan.items(manual.organizer.read(DateInterval(start: manual.today, duration: 86400)), now: manual.at(12))
        .first { $0.kind == .session }
    try check("Registered work keeps its declared minutes",
        declared.map { $0.realMinutes == 45 } ?? false)
}
