import Foundation
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain

/// Focus over the local control channel (T3): status, start, pause, resume, finish, tasks and the session listing.
@MainActor func focusControlChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try plainFocusChecks(root.appendingPathComponent("plain"), check)
    try organizerFocusControlChecks(root.appendingPathComponent("organizer"), check)
    try syncBeforeStartChecks(root.appendingPathComponent("sync-before-start"), check)
}

/// The channel opens before the organizer has loaded its origins: a sync then waits for them instead of reading none.
@MainActor private func syncBeforeStartChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    let mailbox = LocalHistoryMailbox(directory: root.appendingPathComponent("control"), runtime: fixture.runtime)
    mailbox.focusOrganizer = fixture.organizer
    var answer: LocalHistoryMailbox.Response?
    Task { @MainActor in
        answer = await mailbox.handleSyncRequest(LocalHistoryMailbox.Request(token: mailbox.token, operation: "focus_sync", id: nil,
            version: nil, objective: nil, kind: nil, note: nil, start: nil, end: nil))
    }
    spin(timeout: 0.3) { answer != nil }
    try check("A sync sent while the app starts does not answer before the origins are loaded", answer == nil)
    _ = try fixture.start()
    spin { answer != nil }
    try check("…then reads them, after the first read, and answers with every origin (\(answer.map { "\($0.sync?.tasks ?? -1) tasks, \($0.sync?.origins.map { "\($0.name) \($0.status)" } ?? [])" } ?? "no answer"), \(fixture.source.pulls) reads)",
        answer?.sync?.tasks == 5 && answer?.sync?.origins.first?.status == "ok" && fixture.source.pulls >= 2)
}

@MainActor private func ask(_ mailbox: LocalHistoryMailbox, _ operation: String, id: String? = nil, minutes: Int? = nil, objective: String? = nil,
                            kind: String? = nil, task: String? = nil, tasks: [String]? = nil, from: String? = nil, to: String? = nil,
                            token: String? = nil) -> LocalHistoryMailbox.Response {
    mailbox.handleHistoryRequest(LocalHistoryMailbox.Request(token: token ?? mailbox.token, operation: operation, id: id,
        version: nil, objective: objective, kind: kind, note: nil, start: nil, end: nil,
        minutes: minutes, task: task, tasks: tasks, from: from, to: to))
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
    try check("A pause naming another session is refused as stale and changes nothing",
        ask(mailbox, "focus_pause", id: "other").error == "stale_session" && runtime.sessions.snapshot().active?.phase == "running")
    let paused = ask(mailbox, "focus_pause", id: started.focus?.active?.id)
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
    try check("…with its two stretches of focus around the pause", listed.sessions?.first?.segments.count == 2
        && listed.sessions?.first?.segments.allSatisfy { $0.end != nil } == true)
    try check("A range that is reversed, missing or longer than 62 days is refused",
        ask(mailbox, "sessions", from: to, to: from).error == "invalid_fields" && ask(mailbox, "sessions", from: from).error == "invalid_fields"
            && ask(mailbox, "sessions", from: ISO8601DateFormatter().string(from: day.addingTimeInterval(-70 * 86400)), to: to).error == "invalid_fields")
    try check("Without the organizer there are no tasks to offer", ask(mailbox, "focus_tasks").tasks?.isEmpty == true)
    var plain: LocalHistoryMailbox.Response?, wrong: LocalHistoryMailbox.Response?
    Task { @MainActor in
        plain = await mailbox.handleSyncRequest(LocalHistoryMailbox.Request(token: mailbox.token, operation: "focus_sync", id: nil,
            version: nil, objective: nil, kind: nil, note: nil, start: nil, end: nil))
        wrong = await mailbox.handleSyncRequest(LocalHistoryMailbox.Request(token: "wrong", operation: "focus_sync", id: nil,
            version: nil, objective: nil, kind: nil, note: nil, start: nil, end: nil))
    }
    spin { wrong != nil }
    try check("A sync without the organizer says so; with a wrong token it is refused",
        plain?.error == "no_organizer" && wrong?.error == "unauthorized")
}

/// Sends `focus_sync` as a file, the way `deep-work-t3 sync` does, and waits for the answer written after the read.
@MainActor private func sync(_ mailbox: LocalHistoryMailbox) throws -> [String: Any]? {
    let id = UUID().uuidString
    let response = mailbox.directory.appendingPathComponent(id + ".response")
    try JSONSerialization.data(withJSONObject: ["token": mailbox.token, "operation": "focus_sync"])
        .write(to: mailbox.directory.appendingPathComponent(id + ".request"))
    mailbox.process()
    guard spin(until: { FileManager.default.fileExists(atPath: response.path) }) else { return nil }
    defer { try? FileManager.default.removeItem(at: response) }
    return try JSONSerialization.jsonObject(with: Data(contentsOf: response)) as? [String: Any]
}

@MainActor private func organizerFocusControlChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer
    let mailbox = LocalHistoryMailbox(directory: root.appendingPathComponent("control"), runtime: fixture.runtime)
    mailbox.focusOrganizer = organizer
    let practice = fixture.taskID("t1"), blog = fixture.taskID("t5")

    // An agent creates a task in its origin and asks for it at once instead of waiting for the periodic read.
    fixture.source.items["t9"] = TaskItem(origin: .todoist, originID: "t9", title: "Plan de enero", version: "v1")
    try check("A task created in its origin is not listed before the next read",
        ask(mailbox, "focus_tasks").tasks?.contains { $0.originID == "t9" } == false)
    try mailbox.start()
    defer { mailbox.stop() }
    let pulls = fixture.source.pulls
    let synced = try sync(mailbox), summary = synced?["sync"] as? [String: Any]
    let origins = (summary?["origins"] as? [[String: Any]]) ?? []
    try check("A sync reads the origins again and answers when the read ends, with the open tasks and each origin",
        synced?["ok"] as? Bool == true && fixture.source.pulls == pulls + 1 && summary?["tasks"] as? Int == 6
            && summary?["syncedAt"] is String
            && origins.map { "\($0["name"]!):\($0["status"]!)" } == ["Todoist:ok", "Notion:off"]
            && origins.last?["note"] as? String == "sin configurar")
    try check("…and the new task is listed right after", ask(mailbox, "focus_tasks").tasks?.contains { $0.originID == "t9" } == true)
    fixture.source.failPull = true
    let failed = (try sync(mailbox))?["sync"] as? [String: Any]
    try check("An origin that cannot be read is reported with its reason; the rest of the answer still comes",
        ((failed?["origins"] as? [[String: Any]])?.first).map { $0["status"] as? String == "error" && ($0["note"] as? String)?.isEmpty == false } == true
            && failed?["tasks"] as? Int == 6)
    fixture.source.failPull = false
    fixture.source.items["t9"] = nil
    _ = try sync(mailbox)

    let tasks = ask(mailbox, "focus_tasks").tasks ?? []
    try check("Tasks list today's (and overdue) first, each with its origin",
        tasks.first.map { $0.today } == true && tasks.contains { $0.id == practice && $0.today && $0.origin == "todoist" && $0.originID == "t1" }
            && tasks.contains { $0.id == blog && !$0.today } && tasks.firstIndex { !$0.today }! > tasks.lastIndex { $0.today }!)
    let day = OrganizerFixture.day(fixture.today)
    organizer.gestorToday = try GestorDay.decode(gestorDayJSON(day, items: [gestorItem("t5", "Ideas para el blog")]), day: day)
    let planned = ask(mailbox, "focus_tasks").tasks ?? []
    try check("Gestor's list for today comes first and counts as today, even without a due date",
        planned.first.map { $0.id == blog && $0.today } == true && planned.contains { $0.id == practice && $0.today })
    organizer.gestorToday = nil
    try check("An unknown task is refused before anything starts",
        ask(mailbox, "focus_start", minutes: 60, task: "missing").error == "unknown_task" && organizer.openSession == nil)

    let started = ask(mailbox, "focus_start", minutes: 60, task: practice)
    let block = fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == practice }
    try check("With the organizer a start makes a block from this minute for its length, named for the project",
        started.ok && started.warning == nil && block.map { $0.title == "Universidad"
            && CalendarDates.parse($0.start) == fixture.at(14) && CalendarDates.parse($0.end) == fixture.at(15) } == true)
    try check("…starts that block's session with the task active, as the status reports",
        organizer.openSession.map { organizer.sessionBlock($0) == block?.eventID } == true && organizer.activeTask == practice
            && started.focus?.active?.task?.id == practice && started.focus?.organizer == true)
    try check("The open session lists its task", ask(mailbox, "sessions", from: ISO8601DateFormatter().string(from: fixture.today),
        to: ISO8601DateFormatter().string(from: fixture.today.addingTimeInterval(86400))).sessions?.first?.tasks.map(\.id) == [practice])
    var finishedIDs: [String] = []
    organizer.onSessionFinished = { finishedIDs.append($0) }
    organizer.sessionChanged()
    let first = started.focus?.active?.id
    _ = ask(mailbox, "focus_finish", id: first)
    organizer.sessionChanged(); organizer.sessionChanged()
    try check("Its end is announced once (the T3 closing trigger), wherever it was finished", finishedIDs == [first].compactMap { $0 })

    fixture.service.rejectedCreates = ["Universidad", "Libre"]
    let offline = ask(mailbox, "focus_start", minutes: 25, task: practice)
    try check("A refused block cannot leave its task running on a free timer",
        !offline.ok && offline.error == "calendar_block_failed" && offline.focus?.active == nil && organizer.openSession == nil
            && fixture.service.events.filter { OrganizerPlan.taskID(url: $0.url) == practice }.count == 1)
    let free = ask(mailbox, "focus_start", minutes: 25, objective: "Libre")
    try check("A timer without any task still works offline", free.ok && free.warning == "calendar_block_failed"
        && free.focus?.active?.targetMs == 25 * 60000 && free.focus?.active?.task == nil)
    _ = ask(mailbox, "focus_finish")

    fixture.service.rejectedCreates = []
    let named = ask(mailbox, "focus_start", minutes: 30, objective: "Validar las capturas", task: practice)
    try check("An objective named apart from the task is the session's objective, with the task still active",
        named.ok && named.warning == nil && named.focus?.active?.objective == "Validar las capturas"
            && named.focus?.active?.task?.id == practice)
    _ = ask(mailbox, "focus_finish")

    let total = fixture.service.events.count
    let invalid = ask(mailbox, "focus_start_block", minutes: 45, tasks: [practice, "missing"])
    try check("An invalid task prevents any part of a T3 block from starting",
        invalid.error == "unknown_task" && organizer.openSession == nil && fixture.service.events.count == total)
    let group = ask(mailbox, "focus_start_block", minutes: 45, tasks: [practice, blog, practice])
    try check("T3 starts one block for all selected tasks and only the first receives time",
        group.ok && fixture.service.events.count == total + 1 && group.focus?.active?.task?.id == practice
            && group.focus?.active?.blockTasks.map(\.id) == [practice, blog]
            && organizer.runningBlock.map(organizer.checklist) == [practice, blog])
    _ = ask(mailbox, "focus_finish")

    let folder = root.appendingPathComponent("trigger")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let script = folder.appendingPathComponent("launcher"), out = folder.appendingPathComponent("args")
    try "#!/bin/sh\necho \"$@\" > '\(out.path)'\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    let pointer = folder.appendingPathComponent("pointer")
    try check("Without the bridge's pointer nothing is launched", T3CloseTrigger.run("S1", pointer: pointer) == nil)
    try script.path.write(to: pointer, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: pointer.path)
    try check("A pointer others can write is ignored", T3CloseTrigger.run("S1", pointer: pointer) == nil)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pointer.path)
    let process = T3CloseTrigger.run("S1", pointer: pointer)
    process?.waitUntilExit()
    try check("With it, the bridge is asked to close that session", (try? String(contentsOf: out, encoding: .utf8)) == "auto-close S1\n")
}
