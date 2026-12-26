import Foundation
import TasksDomain

func engineChecks(_ checks: Checks, _ root: URL) async throws {
    try await syncChecks(checks, root)
    try await retryChecks(checks, root)
    try await stopChecks(checks, root)
    try await repeatingChecks(checks, root)
    try await sameFieldChecks(checks, root)
    try await uncertainChecks(checks, root)
    try await unsentChecks(checks, root)
    try await undoChecks(checks, root)
    try await deleteChecks(checks, root)
    try await restartChecks(checks, root)
    try await recoveryChecks(checks, root)
}

private func unit(_ title: String, _ writes: [TaskWrite], dependsOn: [String] = []) -> TaskWriteUnit {
    TaskWriteUnit(title: title, writes: writes, dependsOn: dependsOn)
}

private func syncChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "sync")
    h.source.seed("a", title: "Leer", due: TaskDue(date: "2026-11-08")); h.source.seed("b", title: "Sub")
    h.source.remote["b"]!.parentOriginID = "a"
    await h.engine.refresh()
    let first = h.local("a").id
    try checks.check("A refresh error says why: bad token, no access to the base, offline",
        TaskSourceError.rejected(status: 401, message: "").reason.contains("token")
        && TaskSourceError.rejected(status: 404, message: "Could not find database").reason == "la conexión no tiene acceso a la base"
        && TaskSourceError.network("offline").reason == "sin conexión")
    try checks.check("Full pull assigns local ids and resolves parents", h.engine.store.items.count == 2 && h.local("b").parentID == first)
    h.source.edit("a") { $0.due = TaskDue(date: "2026-11-10") }; h.source.delete("b")
    await h.engine.refresh()
    try checks.check("Incremental pull keeps the local id and drops deleted tasks", h.local("a").id == first && h.engine.store.items.count == 1)
    try checks.check("Later due observed in sync counts as postponed", h.local("a").postponedCount == 1)
    await h.engine.confirm(units: [unit("Mover", [TaskWrite(.setDue(TaskDue(date: "2026-11-12")), taskID: first)])])
    await h.engine.refresh()
    try checks.check("Later due via Deep Work counts once, not again when synced", h.local("a").postponedCount == 2)
    var described = h.local("a"); described.notes = "Capítulo 3"
    let synced = await h.engine.notes(for: described), none = await h.engine.notes(for: h.local("a"))
    try checks.check("A task's description is its synced one; a source without on-demand notes gives none", synced == "Capítulo 3" && none == nil)
    var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(described)) as! [String: Any]
    legacy["notes"] = nil
    let decoded = try JSONDecoder().decode(TaskItem.self, from: JSONSerialization.data(withJSONObject: legacy))
    try checks.check("A cached task written before descriptions existed still decodes, without one", decoded.notes == nil && decoded.title == "Leer")
}

private func retryChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "retry")
    h.source.seed("a", title: "Diseño"); await h.engine.refresh()
    // Server applied the create but the response was lost: retry with the same operation id.
    h.source.lostResponses = [.network("timeout")]
    let create = TaskWrite(.create(title: "Nueva", due: nil, origin: .todoist, parent: h.local("a").id))
    let created = await h.engine.confirm(units: [unit("Crear", [create])])
    try checks.check("Retry of a create with the same id leaves one copy",
                     created[0].status == .applied && h.source.remote.values.filter { $0.title == "Nueva" }.count == 1 && h.source.applyCalls == 2)
    try checks.check("Created task enters the cache with its local id and parent", h.engine.store.item(id: create.taskID)?.parentID == h.local("a").id)
    h.source.applyErrors = [.retryable(status: 429, retryAfter: 7), .retryable(status: 503, retryAfter: nil)]
    let done = await h.engine.confirm(units: [unit("Hecho", [TaskWrite(.complete, taskID: h.local("a").id)])])
    try checks.check("429/5xx retried with Retry-After and growing waits", done[0].status == .applied && Array(h.delays.suffix(2)) == [7, 2])
    let waits = h.delays.count, before = h.source.applyCalls
    h.source.applyErrors = [.retryable(status: 429, retryAfter: 900)]
    let long = await h.engine.confirm(units: [unit("Luego", [TaskWrite(.setPriority(3), taskID: h.local("a").id)])])
    try checks.check("Asked to wait a quarter of an hour, nobody waits for it: it stays to be sent", long[0].status.isPending && h.delays.count == waits && h.source.applyCalls == before + 1)
    await h.engine.resume()
    try checks.check("…and goes with the next pass", h.engine.store.units.first { $0.id == long[0].id }?.status == .applied)
    // Lost response on an update: the re-read sees the target, nothing is sent twice and the rest of the unit follows.
    h.source.lostResponses = [.network("reset")]; let calls = h.source.applyCalls
    let renamed = await h.engine.confirm(units: [unit("Renombrar", [TaskWrite(.setTitle("Diseño final"), taskID: h.local("a").id),
                                                                                TaskWrite(.setPriority(2), taskID: h.local("a").id)])])
    try checks.check("Field already at target after a lost response counts as applied, and the next write of the unit goes at once",
                     renamed[0].status == .applied && h.source.applyCalls == calls + 2 && h.source.remote[h.local("a").originID]?.priority == 2)
}

/// Several changes of one field, here and on the phone.
private func sameFieldChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "same-field")
    for id in ["c", "d"] { h.source.seed(id, title: id, due: TaskDue(date: "2026-11-08")) }
    let offline: [TaskSourceError] = Array(repeating: .network("offline"), count: 3) // nothing gets to leave
    await h.engine.refresh()
    // Two changes of one title with no connection: the last one wins; what the phone changed is still a conflict.
    for title in ["uno", "dos"] {
        h.now += 60; h.source.readErrors = offline
        await h.engine.confirm(units: [unit(title, [TaskWrite(.setTitle(title), taskID: h.local("d").id)])])
    }
    h.now += 60; h.source.readErrors = []; await h.engine.resume()
    try checks.check("Two changes of one field made offline: the last one stays, with no conflict",
                     h.source.remote["d"]!.title == "dos" && h.engine.units.suffix(2).allSatisfy { $0.status == .applied })
    await h.engine.undo(unitID: h.engine.units.last!.id)
    try checks.check("…and undoing it goes back to the first", h.source.remote["d"]!.title == "uno")
    // The first one left and its answer was lost, whether it got there or not: the second is still Deep Work's own.
    for got in [false, true] {
        for title in ["tres", "cuatro"] {
            h.now += 60; if got { h.source.lostResponses = offline } else { h.source.applyErrors = offline }
            await h.engine.confirm(units: [unit(title, [TaskWrite(.setTitle(title), taskID: h.local("d").id)])])
        }
        h.now += 60; h.source.lostResponses = []; h.source.applyErrors = []; await h.engine.resume()
        try checks.check("Two changes of one field with the first answer lost (\(got ? "it got there" : "it did not")): the last one stays",
                         h.source.remote["d"]!.title == "cuatro" && h.engine.units.suffix(2).allSatisfy { $0.status == .applied })
        h.now += 60; await h.engine.confirm(units: [unit("uno", [TaskWrite(.setTitle("uno"), taskID: h.local("d").id)])])
    }
    // Reopened and not heard, and the origin back before anything else is asked: done again, it goes behind and it ends done.
    h.now += 60; await h.engine.confirm(units: [unit("hecha", [TaskWrite(.complete, taskID: h.local("d").id)])])
    h.now += 60; h.source.applyErrors = [.network("500"), .network("500"), .network("500")]
    await h.engine.confirm(units: [unit("reabrir", [TaskWrite(.uncomplete, taskID: h.local("d").id)])])
    h.now += 60; h.source.applyErrors = []
    await h.engine.confirm(units: [unit("otra vez", [TaskWrite(.complete, taskID: h.local("d").id)])]); await h.engine.resume()
    try checks.check("Reopened with no answer and done again once the origin is back: it ends done",
                     h.source.remote["d"]!.completed && h.engine.units.suffix(2).allSatisfy { $0.status == .applied })
    h.now += 60; await h.engine.confirm(units: [unit("abierta", [TaskWrite(.uncomplete, taskID: h.local("d").id)])])
    // Made with no connection, and renamed and done before it was there: it ends as asked, once.
    h.now += 60; h.source.applyErrors = offline
    let made = TaskWrite(.create(title: "nueva", due: nil, origin: .todoist, parent: nil))
    await h.engine.confirm(units: [unit("nueva", [made])])
    for change in [TaskChange.setTitle("nueva y otra"), .complete] { h.now += 60; h.source.applyErrors = offline; await h.engine.confirm(units: [unit("más", [TaskWrite(change, taskID: made.taskID)])]) }
    h.now += 60; h.source.applyErrors = []; await h.engine.resume()
    let there = h.source.remote.values.filter { $0.title.hasPrefix("nueva") }
    try checks.check("What is said of a task made offline goes behind it (\(h.engine.units.suffix(3).map { "\($0.status)" }))", there.map(\.title) == ["nueva y otra"] && there.first?.completed == true)
    // What only takes back changes still on their way is known as such; anything else is a change of its own.
    let item = h.local("d").id
    h.now += 60; h.source.readErrors = offline; await h.engine.confirm(units: [unit("cinco", [TaskWrite(.setTitle("cinco"), taskID: item)])])
    let going = h.engine.units
    try checks.check("The opposite of a change on its way takes it back; another change does not",
                     TaskSyncEngine.takenBack(by: .setTitle("uno"), of: item, in: going) == [going.last!.id] && TaskSyncEngine.takenBack(by: .setTitle("seis"), of: item, in: going) == nil
                         && TaskSyncEngine.takenBack(by: .setPriority(4), of: item, in: going) == nil && TaskSyncEngine.takenBack(by: .delete, of: item, in: going) == nil)
    await h.engine.undo(unitID: going.last!.id); h.source.readErrors = []
    // The phone put back a value an old change of this Mac had left: it is the phone's now.
    let wednesday = TaskDue(date: "2026-11-11"), friday = TaskDue(date: "2026-11-13")
    h.now += 60; await h.engine.confirm(units: [unit("Miércoles", [TaskWrite(.setDue(wednesday), taskID: h.local("d").id)])])
    h.source.edit("d") { $0.due = TaskDue(date: "2026-11-12") }; await h.engine.refresh()
    h.now += 60; h.source.readErrors = offline
    let late = await h.engine.confirm(units: [unit("Viernes", [TaskWrite(.setDue(friday), taskID: h.local("d").id)])])
    h.source.edit("d") { $0.due = wednesday }; h.now += 60; h.source.readErrors = []; await h.engine.resume()
    try checks.check("The phone going back to an old value of this Mac is a conflict, never written over",
                     h.engine.status(of: late[0].id) == .conflict && h.source.remote["d"]!.due == wednesday)
    // Notion keeps one status: reopened here long ago, moved to «En curso» on the phone, completed here from an old copy.
    h.source.edit("c") { $0.status = "Hecho"; $0.completed = true }; await h.engine.refresh()
    h.now += 60; await h.engine.confirm(units: [unit("Reabrir", [TaskWrite(.uncomplete, taskID: h.local("c").id)])])
    h.source.edit("c") { $0.status = "En curso"; $0.completed = false }
    h.now += 3600
    let done = await h.engine.confirm(units: [unit("Completar", [TaskWrite(.complete, taskID: h.local("c").id)])])
    try checks.check("A status the phone moved is a conflict too, whatever this Mac had left before",
                     done[0].status == .conflict && h.source.remote["c"]!.status == "En curso")
}

/// Todoist moves a task that repeats to its next date when it is done, and never closes it.
private func repeatingChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "repeating"), offline: [TaskSourceError] = Array(repeating: .network("offline"), count: 3)
    h.source.seed("r", title: "Regar", due: TaskDue(date: "2026-11-08")); h.source.edit("r") { $0.repeats = "every day" }
    await h.engine.refresh()
    func close() async -> TaskWriteUnit { h.now += 60; return await h.engine.confirm(units: [unit("Hecha", [TaskWrite(.complete, taskID: h.local("r").id)])])[0] }
    func date() -> String? { h.source.remote["r"]?.due?.date }
    let done = await close()
    try checks.check("Done, one that repeats is on its next date: that is no conflict", done.status == .applied && date() == "2026-11-09" && h.local("r").due?.date == "2026-11-09")
    h.source.lostResponses = offline; let lost = await close()
    h.source.lostResponses = []; await h.engine.resume()
    try checks.check("Its answer lost, it is not done again", h.engine.status(of: lost.id) == .applied && date() == "2026-11-10")
    h.source.readErrors = offline; let first = await close()
    h.source.readErrors = offline; let again = await close()
    h.source.readErrors = []; h.now += 60; await h.engine.resume()
    try checks.check("Pressed twice with no connection, it moves one date", [first, again].allSatisfy { h.engine.status(of: $0.id) == .applied } && date() == "2026-11-11")
    let next = await close()
    try checks.check("Done again later, it moves on", next.status == .applied && date() == "2026-11-12")
    await h.engine.undo(unitID: next.id)
    try checks.check("Undoing it is not possible, and nobody says it was", h.engine.status(of: next.id) == .undoConflict && date() == "2026-11-12" && h.engine.pending.isEmpty)
    // Done, its answer lost, and taken back before knowing: it had got there, so it is not undone either.
    h.source.readErrors = []; h.source.lostResponses = [.network("offline")]; h.source.beforeApply = { h.source.readErrors = offline + offline }
    let gone = await close()
    try checks.check("Its answer lost and nothing to read, it waits", gone.status == .pending)
    h.source.readErrors = []; h.source.lostResponses = []; await h.engine.undo(unitID: gone.id)
    try checks.check("Undone without knowing that it got there: refused as well", h.engine.status(of: gone.id) == .undoConflict && date() == "2026-11-13")
    // Asked for with no connection, and done in Todoist meanwhile: it does not skip a date.
    h.source.readErrors = offline; let late = await close()
    h.source.readErrors = []; h.source.edit("r") { $0.due = TaskDue(date: "2026-11-14") }; await h.engine.resume()
    try checks.check("Done there too before it left, it is not done twice", h.engine.status(of: late.id) == .conflict && date() == "2026-11-14")
    h.source.beforeApply = { h.source.edit("r") { $0.title = "Regar las plantas" } }
    let edited = await close()
    try checks.check("Edited elsewhere at the same time, it is still a conflict", edited.status == .conflict)
}

private func stopChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "stop")
    for id in ["a", "b", "c", "d"] { h.source.seed(id, title: id, due: TaskDue(date: "2026-11-08")) }
    await h.engine.refresh()
    let target = TaskDue(date: "2026-11-09")
    // Phone edit before the retry: never overwritten.
    h.source.applyErrors = [.network("offline"), .network("offline"), .network("offline")]
    let moved = await h.engine.confirm(units: [unit("Mover a", [TaskWrite(.setDue(target), taskID: h.local("a").id)])])
    try checks.check("Exhausted network retries keep the unit pending", moved[0].status == .pending && h.engine.pending.count == 1)
    h.source.edit("a") { $0.due = TaskDue(date: "2026-11-15") }
    await h.engine.resume()
    try checks.check("Field changed on the phone before the retry is a conflict with its value visible",
                     h.engine.units[0].status == .conflict && h.engine.units[0].writes[0].state == .conflict(.due(TaskDue(date: "2026-11-15")))
                     && h.source.remote["a"]!.due == TaskDue(date: "2026-11-15"))
    // Deleted before the retry: stops and reports.
    h.source.applyErrors = [.network("offline"), .network("offline"), .network("offline")]
    let gone = await h.engine.confirm(units: [unit("Mover b", [TaskWrite(.setDue(target), taskID: h.local("b").id)])])
    h.source.delete("b"); await h.engine.resume()
    try checks.check("Task deleted before the retry stops and reports", h.engine.status(of: gone[0].id) == .failed
                     && h.engine.units.first { $0.id == gone[0].id }!.writes[0].state == .failed("deleted"))
    // One failing item never stops the others; other 4xx is not retried.
    let calls = h.source.applyCalls
    h.source.beforeApply = nil
    let units = [unit("c", [TaskWrite(.complete, taskID: h.local("c").id)]),
                 unit("x", [TaskWrite(.complete, taskID: "missing")]),
                 unit("d", [TaskWrite(.complete, taskID: h.local("d").id)])]
    h.source.applyErrors = [.rejected(status: 403, message: "forbidden")]
    let results = await h.engine.confirm(units: units)
    try checks.check("One failing item does not stop the others; 4xx is not retried",
                     results.map(\.status) == [.failed, .failed, .applied] && h.source.applyCalls == calls + 2)
    // Edit interleaved between read and write: read-back shows a jump beyond the expected version.
    h.source.seed("e", title: "e"); await h.engine.refresh()
    h.source.beforeApply = { h.source.edit("e") { $0.title = "e (móvil)" } }
    let interleaved = await h.engine.confirm(units: [unit("e", [TaskWrite(.complete, taskID: h.local("e").id)])])
    try checks.check("Interleaved edit between read and write ends in conflict", interleaved[0].status == .conflict)
    // Accepted but not stored by the origin: a per-item error, not a conflict.
    h.source.ignoreEstimates = true
    let ignored = await h.engine.confirm(units: [unit("est", [TaskWrite(.setEstimate(30), taskID: h.local("e").id)])])
    try checks.check("A change the origin accepts but ignores is an error, not a conflict", ignored[0].writes[0].state == .failed("ignored by origin"))
    h.source.ignoreEstimates = false
    // A due moment that already passed is sent all the same.
    let late = await h.engine.confirm(units: [unit("late", [TaskWrite(.setDue(TaskDue(date: "2026-11-07")), taskID: h.local("d").id)])])
    try checks.check("A date already past is written too", late[0].status == .applied && h.source.remote["d"]?.due?.date == "2026-11-07")
    // Pre-check failure in a multi-write unit sends nothing.
    h.source.seed("f", title: "f"); h.source.seed("g", title: "g"); await h.engine.refresh()
    let pair = unit("pair", [TaskWrite(.complete, taskID: h.local("f").id), TaskWrite(.setTitle("g2"), taskID: h.local("g").id)])
    let confirmedPair = pair
    h.source.applyErrors = [.network("x"), .network("x"), .network("x")]
    _ = await h.engine.confirm(units: [confirmedPair])
    h.source.edit("g") { $0.title = "g (móvil)" }
    await h.engine.resume()
    try checks.check("A unit whose pre-check fails writes nothing", h.engine.status(of: pair.id) == .conflict && h.source.remote["f"]!.completed == false)
    // Dependent unit waits for its prerequisite.
    h.source.seed("h", title: "h"); h.source.seed("i", title: "i"); await h.engine.refresh()
    let first = unit("Diseño", [TaskWrite(.setTitle("h2"), taskID: h.local("h").id)])
    let second = unit("Práctica 4", [TaskWrite(.setTitle("i2"), taskID: h.local("i").id)], dependsOn: [first.id])
    h.source.applyErrors = [.network("x"), .network("x"), .network("x")]
    let both = await h.engine.confirm(units: [second, first])
    try checks.check("Dependents wait for a failed prerequisite and are not sent",
                     both[0].status == .waiting(on: [first.id]) && h.source.remote["i"]!.title == "i")
    await h.engine.resume()
    try checks.check("Waiting unit is sent once its prerequisite applies", h.engine.status(of: second.id) == .applied && h.engine.status(of: first.id) == .applied)
    // What is said of a task whose creation has not left yet goes behind it, also through a restart.
    func born(_ title: String) -> (made: TaskWriteUnit, urgent: TaskWriteUnit) {
        let create = TaskWrite(.create(title: title, due: nil, origin: .todoist, parent: nil)), made = unit(title, [create])
        return (made, unit(title, [TaskWrite(.setPriority(1), taskID: create.taskID)], dependsOn: [made.id]))
    }
    let call = born("Llamar"), offline = [TaskSourceError.network("x"), .network("x"), .network("x")]
    h.source.applyErrors = offline
    _ = await h.engine.confirm(units: [call.made]); h.source.applyErrors = offline; let queued = await h.engine.confirm(units: [call.urgent])
    _ = try h.restart()
    let kept = h.engine.status(of: call.urgent.id) == .waiting(on: [call.made.id])
    await h.engine.resume()
    try checks.check("The priority of a task still to be created waits behind it, survives a restart and goes with it",
        queued[0].status == .waiting(on: [call.made.id]) && kept && h.source.remote.values.filter { $0.title == "Llamar" }.map(\.priority) == [1] && h.engine.pending.isEmpty)
    // The network back when something is said of it: both go at once, the task first.
    let soon = born("Pronto"); h.source.applyErrors = offline
    _ = await h.engine.confirm(units: [soon.made]); let together = await h.engine.confirm(units: [soon.urgent])
    try checks.check("With the network back, what is said of a waiting task takes it along, in order",
        together[0].status == .applied && h.engine.status(of: soon.made.id) == .applied && h.source.remote.values.filter { $0.title == "Pronto" }.map(\.priority) == [1])
    // Todoist refuses the task: nothing is left waiting for it.
    let spam = born("Rechazada")
    h.source.applyErrors = offline
    _ = await h.engine.confirm(units: [spam.made]); h.source.applyErrors = offline; _ = await h.engine.confirm(units: [spam.urgent])
    h.source.applyErrors = [.rejected(status: 403, message: "forbidden")]
    await h.engine.resume(); await h.engine.resume()
    try checks.check("A refused creation takes what waited behind it along, and nothing stays pending for ever",
        h.engine.status(of: spam.made.id) == .failed && h.engine.status(of: spam.urgent.id) == .undone && h.engine.pending.isEmpty && !h.source.remote.values.contains { $0.title == "Rechazada" })
}

private func uncertainChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "uncertain")
    h.source.applyErrors = [.uncertain("502")]
    let lost = TaskWrite(.create(title: "Notion", due: nil, origin: .todoist, parent: nil))
    let result = await h.engine.confirm(units: [unit("Crear", [lost])])
    await h.engine.resume()
    try checks.check("Uncertain create is never retried automatically", result[0].status == .uncertain && h.source.applyCalls == 1)
    await h.engine.refresh()
    try checks.check("Not reconciled before the request window ends", h.engine.status(of: result[0].id) == .uncertain)
    h.now = h.now.addingTimeInterval(200); await h.engine.refresh()
    try checks.check("Not found after the window: «sin confirmar»", h.engine.status(of: result[0].id) == .unconfirmed)
    // Created on the server, answered with an error: reconciliation finds it by operation id.
    h.source.lostResponses = [.uncertain("500")]
    let found = await h.engine.confirm(units: [unit("Crear 2", [TaskWrite(.create(title: "Notion 2", due: nil, origin: .todoist, parent: nil))])])
    h.now = h.now.addingTimeInterval(200); await h.engine.refresh()
    try checks.check("Uncertain create found by operation id counts as applied once",
                     h.engine.status(of: found[0].id) == .applied && h.engine.store.items.filter { $0.title == "Notion 2" }.count == 1)
    // Permanent 400 during lookup (e.g. missing «Deep Work id» column): moves to unconfirmed instead of looping forever.
    h.source.applyErrors = [.uncertain("502")]
    h.source.findError = .rejected(status: 400, message: "Deep Work id is not a property that exists.")
    let impossible = await h.engine.confirm(units: [unit("Crear 3", [TaskWrite(.create(title: "Notion 3", due: nil, origin: .todoist, parent: nil))])])
    h.now = h.now.addingTimeInterval(200); await h.engine.refresh()
    let updatedImpossible = h.engine.units.first { $0.id == impossible[0].id }
    try checks.check("Permanent rejection during uncertain lookup moves to unconfirmed instead of hanging forever",
                     updatedImpossible?.status == .unconfirmed
                     && updatedImpossible?.writes.first?.lastError?.contains("Deep Work id is not a property that exists") == true)
    h.source.findError = nil
}

/// Without a network nothing leaves: also Notion's create, which is never sent twice, goes when there is one.
private func unsentChecks(_ checks: Checks, _ root: URL) async throws {
    for (name, error) in [("sin red", TaskSourceError.unsent("-1009")), ("429", .retryable(status: 429, retryAfter: 1))] {
        let h = try Harness(root, "unsent"); h.source.idempotentCreates = false
        h.source.applyErrors = Array(repeating: error, count: 40)
        let sent = await h.engine.confirm(units: [unit("Crear", [TaskWrite(.create(title: "Notion", due: nil, origin: .todoist, parent: nil))])])
        let waiting = sent[0].status == .pending
        _ = try h.restart(); h.source.applyErrors = []
        await h.engine.refresh(); await h.engine.resume()
        try checks.check("A create that never left goes later, once (\(name))", waiting && h.engine.status(of: sent[0].id) == .applied && h.source.remote.count == 1)
    }
}

private func undoChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "undo")
    h.source.seed("a", title: "Diseño", due: TaskDue(date: "2026-11-08")); h.source.seed("b", title: "Práctica 4", due: TaskDue(date: "2026-11-08"))
    await h.engine.refresh()
    let design = unit("Diseño", [TaskWrite(.setDue(TaskDue(date: "2026-11-09")), taskID: h.local("a").id),
                                 TaskWrite(.setLabel("foco", add: true), taskID: h.local("a").id)])
    let practice = unit("Práctica 4", [TaskWrite(.setTitle("Práctica 4 (bloque)"), taskID: h.local("b").id)], dependsOn: [design.id])
    await h.engine.confirm(units: [design, practice])
    let blocked = await h.engine.undo(unitID: design.id)
    try checks.check("Cannot undo a prerequisite while its dependent stays applied", blocked?.status == .undoBlocked(by: [practice.id]) && h.source.remote["a"]!.due == TaskDue(date: "2026-11-09"))
    h.source.edit("b") { $0.title = "Práctica 4 (móvil)" }
    let changed = await h.engine.undo(unitID: practice.id)
    try checks.check("Undo after a later change in the origin is refused and warns", changed?.status == .undoConflict && h.source.remote["b"]!.title == "Práctica 4 (móvil)")
    _ = try h.restart()
    try checks.check("«Depends on …» survives a restart", h.engine.status(of: design.id) == .undoBlocked(by: [practice.id]))
    let again = await h.engine.undo(unitID: design.id)
    try checks.check("Still blocked while the dependent could not be undone", again?.status == .undoBlocked(by: [practice.id]))
    // A clean pair: undo the dependent, then the prerequisite in reverse write order.
    h.source.seed("c", title: "c", due: TaskDue(date: "2026-11-08")); h.source.seed("d", title: "d"); await h.engine.refresh()
    let first = unit("c", [TaskWrite(.setDue(TaskDue(date: "2026-11-10")), taskID: h.local("c").id), TaskWrite(.setTitle("c2"), taskID: h.local("c").id)])
    let withLink = TaskWrite(.create(title: "con enlace", due: nil, origin: .todoist, parent: nil, link: "https://a.es"))
    _ = await h.engine.confirm(units: [unit("Enlace", [withLink])]); await h.engine.refresh()
    try checks.check("an origin that does not read the link back (Notion) does not lose it", h.engine.store.item(id: withLink.taskID)?.link == "https://a.es")
    let created = TaskWrite(.create(title: "nueva", due: nil, origin: .todoist, parent: nil))
    let second = unit("d", [TaskWrite(.complete, taskID: h.local("d").id), created], dependsOn: [first.id])
    await h.engine.confirm(units: [first, second])
    h.source.log = []
    let undoneSecond = await h.engine.undo(unitID: second.id)
    let undoneFirst = await h.engine.undo(unitID: first.id)
    try checks.check("Undo reverts in reverse order, created tasks are discarded",
                     undoneSecond?.status == .undone && undoneFirst?.status == .undone && h.source.log.count == 4
                     && h.source.log[0].hasPrefix("discard:") && h.source.log[1].hasPrefix("d:")
                     && h.source.log[2] == "c:setTitle(\"c\")" && h.source.log[3].hasPrefix("c:setDue"))
    // Undo of a create after a later unit on the same task was undone; refused while a later unit keeps the field.
    let made = TaskWrite(.create(title: "tarea", due: nil, origin: .todoist, parent: nil))
    let createUnit = unit("crear", [made]); await h.engine.confirm(units: [createUnit])
    let rename = unit("renombrar", [TaskWrite(.setTitle("tarea 2"), taskID: made.taskID)]); await h.engine.confirm(units: [rename])
    let refused = await h.engine.undo(unitID: createUnit.id)
    try checks.check("Undo of a create is refused while a later change to that task stays applied", refused?.status == .undoConflict && h.engine.store.item(id: made.taskID) != nil)
    let other = unit("otra", [TaskWrite(.setTitle("c3"), taskID: h.local("c").id)]); let last = unit("última", [TaskWrite(.setTitle("c4"), taskID: h.local("c").id)])
    await h.engine.confirm(units: [other]); await h.engine.confirm(units: [last])
    let superseded = await h.engine.undo(unitID: other.id)
    try checks.check("Undo is refused while a later Deep Work change to the same field stays applied", superseded?.status == .undoConflict && h.source.remote["c"]!.title == "c4")
    let create2 = TaskWrite(.create(title: "tarea b", due: nil, origin: .todoist, parent: nil))
    let createUnit2 = unit("crear b", [create2]); await h.engine.confirm(units: [createUnit2])
    let rename2 = unit("renombrar b", [TaskWrite(.setTitle("tarea b2"), taskID: create2.taskID)]); await h.engine.confirm(units: [rename2])
    await h.engine.undo(unitID: rename2.id)
    let removed = await h.engine.undo(unitID: createUnit2.id)
    try checks.check("Undo of a create succeeds once later changes to that task were undone", removed?.status == .undone && h.engine.store.item(id: create2.taskID) == nil)
    try checks.check("Undo restores the confirmed values", h.source.remote["c"]!.title == "c4" && h.source.remote["c"]!.due == TaskDue(date: "2026-11-08")
                     && h.source.remote["d"]!.completed == false && h.engine.store.item(id: created.taskID) == nil)
}

private func deleteChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "delete")
    h.source.seed("a", title: "Leer", due: TaskDue(date: "2026-11-09"), labels: ["foco"]); h.source.seed("b", title: "Otra")
    await h.engine.refresh()
    let id = h.local("a").id
    let deletion = unit("Borrar Leer", [TaskWrite(.delete, taskID: id)])
    let done = await h.engine.confirm(units: [deletion])
    try checks.check("A delete removes the task in its origin and from the cache", done.first?.status == .applied
        && h.source.remote["a"] == nil && h.engine.store.item(id: id) == nil)
    _ = try h.restart()
    let undone = await h.engine.undo(unitID: deletion.id)
    let back = h.engine.store.item(id: id)
    try checks.check("Undo of a delete (after a restart) puts the same task back under its local id, with a new origin id",
        undone?.status == .undone && back?.title == "Leer" && back?.due == TaskDue(date: "2026-11-09") && back?.labels == ["foco"]
        && back.map { $0.originID != "a" && h.source.remote[$0.originID]?.title == "Leer" } == true)

    h.source.lostResponses = [.network("timeout")]; h.source.applyCalls = 0
    let lost = unit("Borrar Otra", [TaskWrite(.delete, taskID: h.local("b").id)])
    let lostDone = await h.engine.confirm(units: [lost])
    try checks.check("A delete whose answer was lost is applied once the task reads as gone, without a second request",
        lostDone.first?.status == .applied && h.source.remote["b"] == nil && h.source.applyCalls == 1)

    // The answer is lost and the read after it fails; the app quits. After a restart a refresh sees the task gone first.
    h.source.seed("e", title: "Reinicio"); await h.engine.refresh()
    let restartID = h.local("e").id
    h.source.lostResponses = [.network("timeout")]
    h.source.beforeApply = { h.source.readErrors = [.network("a"), .network("b"), .network("c")] }
    let interrupted = unit("Borrar Reinicio", [TaskWrite(.delete, taskID: restartID)])
    _ = await h.engine.confirm(units: [interrupted])
    try checks.check("The interrupted delete reached the origin before the restart", h.source.remote["e"] == nil)
    _ = try h.restart()
    await h.engine.refresh()
    _ = await h.engine.resume()
    let resumed = h.engine.status(of: interrupted.id)
    let reverted = await h.engine.undo(unitID: interrupted.id)
    try checks.check("A delete whose answer was lost before a restart is applied after the refresh removed it, and its undo works",
        resumed == .applied && reverted?.status == .undone && h.engine.store.item(id: restartID)?.title == "Reinicio")

    h.source.seed("c", title: "Fuera"); await h.engine.refresh()
    let outside = unit("Borrar Fuera", [TaskWrite(.delete, taskID: h.local("c").id)])
    h.source.delete("c")
    let gone = await h.engine.confirm(units: [outside])
    try checks.check("A task deleted elsewhere before the send is reported, not counted as Deep Work's", gone.first?.writes.first?.state == .failed("deleted"))

    // Its subtasks go with it in its origin: undone, they come back under it, also with an answer lost halfway and the app closed.
    h.source.seed("p", title: "Mudanza"); h.source.seed("p1", title: "Cajas"); h.source.edit("p1") { $0.parentOriginID = "p" }; h.source.seed("p2", title: "Cinta"); h.source.edit("p2") { $0.parentOriginID = "p1" }
    h.source.seed("p3", title: "Hecha", completed: true); h.source.edit("p3") { $0.parentOriginID = "p" }
    await h.engine.refresh()
    let family = ["p", "p1", "p2"].map { h.local($0).id }, whole = unit("Borrar Mudanza", [TaskWrite(.delete, taskID: family[0])])
    _ = await h.engine.confirm(units: [whole]); await h.engine.refresh()
    let none = !h.source.remote.values.contains { ["Mudanza", "Cajas", "Cinta"].contains($0.title) }
    h.source.beforeApply = { h.source.lostResponses = [] ; h.source.applyErrors = [.network("a"), .network("b"), .network("c")] }
    let half = await h.engine.undo(unitID: whole.id)?.status
    _ = try h.restart(); await h.engine.resume(); await h.engine.refresh()
    func one(_ title: String) -> TaskItem? { let all = h.source.remote.values.filter { $0.title == title }; return all.count == 1 ? all[0] : nil }
    try checks.check("Undo of a delete brings its open subtasks back too, once, each under its own (\(String(describing: half)))",
        none && half == .undoing && h.engine.status(of: whole.id) == .undone && one("Cajas")?.parentOriginID == one("Mudanza")?.originID && one("Cajas") != nil
        && one("Cinta")?.parentOriginID == one("Cajas")?.originID && one("Cinta") != nil && one("Hecha") == nil
        && family.map { h.engine.store.item(id: $0)?.title } == ["Mudanza", "Cajas", "Cinta"] && h.engine.store.item(id: family[2])?.parentID == family[1])

    // One of them refused: the task and the others are back all the same, and how many are missing is known. One closed elsewhere meanwhile is not.
    h.source.seed("q", title: "Viaje"); for (id, title) in [("q1", "Billetes"), ("q2", "Maleta"), ("q3", "Cerrada")] { h.source.seed(id, title: title); h.source.edit(id) { $0.parentOriginID = "q" } }
    await h.engine.refresh(); let trip = h.local("q").id, packing = unit("Borrar Viaje", [TaskWrite(.delete, taskID: trip)]); h.source.edit("q3") { $0.completed = true }
    _ = await h.engine.confirm(units: [packing])
    h.source.beforeApply = { h.source.applyErrors = [.rejected(status: 400, message: "no")] }
    let trimmed = await h.engine.undo(unitID: packing.id); await h.engine.refresh()
    try checks.check("A subtask its origin refuses does not keep the rest from coming back, and it is counted",
        trimmed?.status == .undone && trimmed?.writes[0].missing == 1 && h.engine.store.item(id: trip)?.title == "Viaje" && (one("Billetes") == nil) != (one("Maleta") == nil) && one("Cerrada") == nil
        && (one("Billetes") ?? one("Maleta"))?.parentOriginID == one("Viaje")?.originID)
}

private func restartChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "restart")
    h.source.seed("a", title: "a"); await h.engine.refresh()
    h.source.applyErrors = [.network("offline"), .network("offline"), .network("offline")]
    let pending = await h.engine.confirm(units: [unit("a", [TaskWrite(.complete, taskID: h.local("a").id)])])
    let operation = pending[0].writes[0].operationID
    let restarted = try h.restart()
    try checks.check("Restart restores pending units with their operation ids",
                     restarted.pending.map(\.id) == [pending[0].id] && restarted.units[0].writes[0].operationID == operation)
    await restarted.resume()
    try checks.check("Restored unit completes after restart", restarted.status(of: pending[0].id) == .applied && h.source.remote["a"]!.completed)
    let raw = try String(contentsOf: h.directory.appendingPathComponent("tasks.json"), encoding: .utf8)
    try checks.check("Ledger is one JSON file in the given directory", raw.contains(operation))
}
