import Foundation
@testable import DesktopComposition
import NativeApp
import CalendarDomain

/// Focus over the local control channel (T3): status, start, pause, resume, finish, tasks and the session listing.
@MainActor func focusControlChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try plainFocusChecks(root.appendingPathComponent("plain"), check)
    try organizerFocusControlChecks(root.appendingPathComponent("organizer"), check)
}

@MainActor private func ask(_ mailbox: LocalHistoryMailbox, _ operation: String, minutes: Int? = nil, objective: String? = nil,
                            kind: String? = nil, task: String? = nil, from: String? = nil, to: String? = nil,
                            token: String? = nil) -> LocalHistoryMailbox.Response {
    mailbox.handleHistoryRequest(LocalHistoryMailbox.Request(token: token ?? mailbox.token, operation: operation, id: nil,
        version: nil, objective: objective, kind: kind, note: nil, start: nil, end: nil,
        minutes: minutes, task: task, from: from, to: to))
}

@MainActor private func plainFocusChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock()
    let runtime = try NativeRuntime(directory: root, clock: clock, service: CalendarServiceFake())
    let mailbox = LocalHistoryMailbox(directory: root.appendingPathComponent("control"), runtime: runtime)

    try check("Focus operations need the channel token", ask(mailbox, "focus_status", token: "wrong").error == "unauthorized")
    let idle = ask(mailbox, "focus_status")
    try check("Status without a session has no active one", idle.ok && idle.focus?.active == nil && idle.focus?.organizer == false)
    try check("A start without minutes, beyond 8 h or of an unknown kind is refused without starting",
        ask(mailbox, "focus_start", objective: "x").error == "invalid_fields"
            && ask(mailbox, "focus_start", minutes: 481).error == "invalid_fields"
            && ask(mailbox, "focus_start", minutes: 30, kind: "nap").error == "invalid_fields"
            && runtime.sessions.snapshot().active == nil)
    try check("Pausing without a session is an invalid state", ask(mailbox, "focus_pause").error == "invalid_state")

    let started = ask(mailbox, "focus_start", minutes: 50, objective: "  Escribir memoria  ")
    try check("Without the organizer a start opens a plain session of that length and says so",
        started.ok && started.warning == "no_organizer" && started.focus?.active?.objective == "Escribir memoria"
            && started.focus?.active?.phase == "running" && started.focus?.active?.targetMs == 50 * 60000)
    try check("A second start while one is open is refused as busy", ask(mailbox, "focus_start", minutes: 25).error == "busy")

    clock.now += 10 * 60000
    let paused = ask(mailbox, "focus_pause")
    try check("Pause stops the clock at the time worked", paused.ok && paused.focus?.active?.phase == "paused"
        && paused.focus?.active?.elapsedMs == 10 * 60000 && ask(mailbox, "focus_pause").error == "invalid_state")
    clock.now += 5 * 60000
    let resumed = ask(mailbox, "focus_resume")
    try check("Resume continues without counting the pause", resumed.ok && resumed.focus?.active?.phase == "running"
        && resumed.focus?.active?.elapsedMs == 10 * 60000)
    clock.now += 20 * 60000
    let id = resumed.focus?.active?.id
    let finished = ask(mailbox, "focus_finish")
    try check("Finish closes the session and reports it as the last finished",
        finished.ok && finished.focus?.active == nil && finished.focus?.lastFinished?.id == id
            && finished.focus?.lastFinished?.elapsedMs == 30 * 60000 && ask(mailbox, "focus_finish").error == "invalid_state")

    let day = Date(timeIntervalSince1970: clock.now / 1000)
    let from = ISO8601DateFormatter().string(from: day.addingTimeInterval(-86400)), to = ISO8601DateFormatter().string(from: day.addingTimeInterval(3600))
    let listed = ask(mailbox, "sessions", from: from, to: to)
    try check("Sessions in a range list the finished one with its focus time and end",
        listed.ok && listed.sessions?.count == 1 && listed.sessions?.first?.id == id && listed.sessions?.first?.endedAt != nil
            && listed.sessions?.first?.elapsedMs == 30 * 60000)
    try check("A range that is reversed, missing or longer than 62 days is refused",
        ask(mailbox, "sessions", from: to, to: from).error == "invalid_fields" && ask(mailbox, "sessions", from: from).error == "invalid_fields"
            && ask(mailbox, "sessions", from: ISO8601DateFormatter().string(from: day.addingTimeInterval(-70 * 86400)), to: to).error == "invalid_fields")
    try check("Without the organizer there are no tasks to offer", ask(mailbox, "focus_tasks").tasks?.isEmpty == true)
}

@MainActor private func organizerFocusControlChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer
    let mailbox = LocalHistoryMailbox(directory: root.appendingPathComponent("control"), runtime: fixture.runtime)
    mailbox.focusOrganizer = organizer
    let practice = fixture.taskID("t1"), blog = fixture.taskID("t5")

    let tasks = ask(mailbox, "focus_tasks").tasks ?? []
    try check("Tasks list today's (and overdue) first, each with its origin",
        tasks.first.map { $0.today } == true && tasks.contains { $0.id == practice && $0.today && $0.origin == "todoist" && $0.originID == "t1" }
            && tasks.contains { $0.id == blog && !$0.today } && tasks.firstIndex { !$0.today }! > tasks.lastIndex { $0.today }!)
    try check("An unknown task is refused before anything starts",
        ask(mailbox, "focus_start", minutes: 60, task: "missing").error == "unknown_task" && organizer.openSession == nil)

    let started = ask(mailbox, "focus_start", minutes: 60, task: practice)
    let block = fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == practice }
    try check("With the organizer a start makes a block from this minute for its length, titled after the task",
        started.ok && started.warning == nil && block.map { $0.title == "Práctica 4 de Redes"
            && CalendarDates.parse($0.start) == fixture.at(14) && CalendarDates.parse($0.end) == fixture.at(15) } == true)
    try check("…starts that block's session with the task active, as the status reports",
        organizer.openSession.map { organizer.sessionBlock($0) == block?.eventID } == true && organizer.activeTask == practice
            && started.focus?.active?.task?.id == practice && started.focus?.organizer == true)
    try check("The open session lists its task", ask(mailbox, "sessions", from: ISO8601DateFormatter().string(from: fixture.today),
        to: ISO8601DateFormatter().string(from: fixture.today.addingTimeInterval(86400))).sessions?.first?.tasks.map(\.id) == [practice])
    _ = ask(mailbox, "focus_finish")

    fixture.service.rejectedCreates = ["Sin calendario"]
    let offline = ask(mailbox, "focus_start", minutes: 25, objective: "Sin calendario")
    try check("When Calendar refuses the block the session still starts, without a block, and says so",
        offline.ok && offline.warning == "calendar_block_failed" && offline.focus?.active?.objective == "Sin calendario"
            && offline.focus?.active?.targetMs == 25 * 60000 && !fixture.service.events.contains { $0.title == "Sin calendario" })
}
