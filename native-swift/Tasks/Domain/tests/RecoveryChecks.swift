import Foundation
import TasksDomain

/// Lost answers, quits mid-request and edits elsewhere around writes and undos.
func recoveryChecks(_ checks: Checks, _ root: URL) async throws {
    try await crashedCreateChecks(checks, root)
    try await interleavedUnitChecks(checks, root)
    try await inFlightUndoChecks(checks, root)
    try await undoContinuityChecks(checks, root)
    try await undoRetryChecks(checks, root)
    try await undoVerifyChecks(checks, root)
    try await uncertainUndoChecks(checks, root)
    try await vanishedCreateUndoChecks(checks, root)
    try await unreadCreateChecks(checks, root)
    try await damagedFileChecks(checks, root)
    try await lostAnswerContinuityChecks(checks, root)
    try await lostAnswerPriorityChecks(checks, root)
    try await retriedUndoChecks(checks, root)
    try await statusTargetChecks(checks, root)
}

private func unit(_ title: String, _ writes: [TaskWrite]) -> TaskWriteUnit { TaskWriteUnit(title: title, writes: writes) }
private let offline: [TaskSourceError] = Array(repeating: .network("offline"), count: 3)

private func crashedCreateChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "crashed-create"); h.source.idempotentCreates = false
    let ledger = h.directory.appendingPathComponent("tasks.json"), snapshot = h.directory.appendingPathComponent("before-answer.json")
    h.source.beforeApply = { try? FileManager.default.copyItem(at: ledger, to: snapshot) }
    let create = TaskWrite(.create(title: "Notion", due: nil, origin: .todoist, parent: nil))
    let created = await h.engine.confirm(units: [unit("Crear", [create])])
    // The app quits after the origin created it and before the answer reached the ledger.
    try FileManager.default.removeItem(at: ledger); try FileManager.default.moveItem(at: snapshot, to: ledger)
    _ = try h.restart(); await h.engine.resume()
    try checks.check("A create sent before a quit is not sent again by an origin without idempotent creates",
                     h.source.applyCalls == 1 && h.source.remote.count == 1 && h.engine.status(of: created[0].id) == .uncertain)
    h.now = h.now.addingTimeInterval(200); await h.engine.refresh()
    try checks.check("That create is recovered by its operation id after the window",
                     h.engine.status(of: created[0].id) == .applied && h.engine.store.items.count == 1)
    try checks.check("A create imported by a pull before its reconciliation keeps the write's local id",
                     h.engine.store.item(id: create.taskID)?.originID == h.source.remote.keys.first
                     && h.engine.units[0].writes[0].taskID == create.taskID)
}

private func interleavedUnitChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "interleaved-unit")
    h.source.seed("f", title: "f"); h.source.seed("g", title: "g"); await h.engine.refresh()
    // g changes on the phone while f is being written, after the unit's pre-check read it.
    h.source.beforeApply = { h.source.edit("g") { $0.title = "g (móvil)" } }
    let pair = await h.engine.confirm(units: [unit("pair", [TaskWrite(.complete, taskID: h.local("f").id),
                                                            TaskWrite(.setTitle("g2"), taskID: h.local("g").id)])])
    try checks.check("Each write of a unit is read again right before it is sent",
                     pair[0].writes[1].state == .conflict(.title("g (móvil)")) && h.source.remote["g"]!.title == "g (móvil)"
                     && h.source.remote["f"]!.completed)
}

private func inFlightUndoChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "in-flight-undo")
    h.source.seed("a", title: "a"); await h.engine.refresh()
    // The origin applies the rename, the answer is lost and the reads before the retry fail.
    h.source.lostResponses = [.network("lost")]
    h.source.beforeApply = { h.source.readErrors = offline }
    let sent = await h.engine.confirm(units: [unit("Renombrar", [TaskWrite(.setTitle("a2"), taskID: h.local("a").id)])])
    let undone = await h.engine.undo(unitID: sent[0].id)
    try checks.check("Undo of a sent write with an unknown result reconciles it and reverts what the origin applied",
                     sent[0].status == .pending && undone?.status == .undone && h.source.remote["a"]!.title == "a")
}

private func undoContinuityChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "undo-continuity")
    h.source.seed("a", title: "A"); await h.engine.refresh()
    let rename = unit("B", [TaskWrite(.setTitle("B"), taskID: h.local("a").id)])
    await h.engine.confirm(units: [rename])
    h.source.edit("a") { $0.title = "C" }
    await h.engine.confirm(units: [unit("Mover", [TaskWrite(.setDue(TaskDue(date: "2026-11-12")), taskID: h.local("a").id)])])
    let refused = await h.engine.undo(unitID: rename.id)
    try checks.check("A later Deep Work write does not make an earlier outside edit undoable",
                     refused?.status == .undoConflict && h.source.remote["a"]!.title == "C")
    let create = TaskWrite(.create(title: "nueva", due: nil, origin: .todoist, parent: nil))
    let createUnit = unit("Crear", [create]); await h.engine.confirm(units: [createUnit])
    let created = h.engine.store.item(id: create.taskID)!.originID
    h.source.edit(created) { $0.title = "nueva (móvil)" }
    let move = unit("Mover nueva", [TaskWrite(.setDue(TaskDue(date: "2026-11-12")), taskID: create.taskID)])
    await h.engine.confirm(units: [move])
    let moveUndone = await h.engine.undo(unitID: move.id)
    let kept = await h.engine.undo(unitID: createUnit.id)
    try checks.check("A create edited elsewhere is not discarded after Deep Work's later writes are undone",
                     moveUndone?.status == .undone && kept?.status == .undoConflict && h.source.remote[created]?.title == "nueva (móvil)")
}

private func undoRetryChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "undo-retry")
    h.source.seed("a", title: "a"); await h.engine.refresh()
    let rename = unit("Renombrar", [TaskWrite(.setTitle("a2"), taskID: h.local("a").id)])
    await h.engine.confirm(units: [rename])
    h.source.applyErrors = [.network("offline")]
    h.onSleep = { h.source.edit("a") { $0.title = "a (móvil)" }; h.onSleep = nil }
    let result = await h.engine.undo(unitID: rename.id)
    try checks.check("Each undo retry reads and validates the task again; an edit between attempts is kept",
                     result?.status == .undoConflict && h.source.remote["a"]!.title == "a (móvil)")
}

private func undoVerifyChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "undo-verify")
    h.source.seed("a", title: "a"); await h.engine.refresh()
    let estimate = unit("Estimar", [TaskWrite(.setEstimate(30), taskID: h.local("a").id)])
    await h.engine.confirm(units: [estimate])
    h.source.ignoreEstimates = true
    let ignored = await h.engine.undo(unitID: estimate.id)
    try checks.check("An undo the origin accepts but ignores is reported, not counted as undone",
                     ignored?.writes[0].undo == .failed("ignored by origin") && ignored?.status == .undoConflict)
    h.source.ignoreEstimates = false
    let rename = unit("Renombrar", [TaskWrite(.setTitle("a2"), taskID: h.local("a").id)])
    await h.engine.confirm(units: [rename])
    h.source.beforeApply = { h.source.readErrors = offline }
    let unverified = await h.engine.undo(unitID: rename.id)
    await h.engine.resume()
    try checks.check("An undo whose read-back fails stays «deshaciendo…» until a later read confirms it",
                     unverified?.status == .undoing && h.engine.status(of: rename.id) == .undone && h.source.remote["a"]!.title == "a")
}

/// Found by the stories: created, its answer lost, deleted in Todoist itself and undone here, it said «deshaciendo…» for ever.
private func vanishedCreateUndoChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "vanished-create-undo")
    h.source.lostResponses = offline
    let made = await h.engine.confirm(units: [unit("Crear", [TaskWrite(.create(title: "Pan", due: nil, origin: .todoist, parent: nil))])])
    h.source.delete(h.source.remote.keys.first!)
    let undone = await h.engine.undo(unitID: made[0].id); await h.engine.resume()
    try checks.check("Undoing a create that somebody already deleted ends", made[0].status == .pending && undone?.status == .undone && h.engine.pending.isEmpty && h.source.remote.isEmpty)
}

/// Found by the stories: without that reading the next refresh gave the task another id, and the iPhone and its block lost it.
private func unreadCreateChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "unread-create")
    h.source.beforeApply = { h.source.readErrors = offline }
    let create = TaskWrite(.create(title: "Pan", due: nil, origin: .todoist, parent: nil))
    let made = await h.engine.confirm(units: [unit("Crear", [create])])
    h.source.readErrors = []; await h.engine.refresh()
    try checks.check("A create whose read-back failed keeps its id when it comes with a refresh",
                     made[0].status == .applied && h.engine.store.items.map(\.id) == [create.taskID])
}

private func damagedFileChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "damaged"), broken = Data("{\"items\":[".utf8)
    try FileManager.default.createDirectory(at: h.directory, withIntermediateDirectories: true); try broken.write(to: h.engine.store.fileURL); let store = TaskStore(directory: h.directory); let read: Void? = try? store.load(); try store.save()
    let kept = try FileManager.default.contentsOfDirectory(at: h.directory, includingPropertiesForKeys: nil).first { $0.lastPathComponent.contains("ilegible") }
    try checks.check("A damaged task file is copied aside before anything writes over it", try read == nil && kept.map { try Data(contentsOf: $0) } == broken)
}

private func uncertainUndoChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "uncertain-undo")
    h.source.lostResponses = [.uncertain("500")]
    let made = await h.engine.confirm(units: [unit("Crear", [TaskWrite(.create(title: "Notion", due: nil, origin: .todoist, parent: nil))])])
    let undoing = await h.engine.undo(unitID: made[0].id)
    h.now = h.now.addingTimeInterval(200); await h.engine.refresh()
    try checks.check("Undo of an uncertain create keeps its own operation id and discards the create once found",
                     undoing?.status == .undoing && undoing?.writes[0].undoOperationID != nil
                     && h.engine.status(of: made[0].id) == .undone && h.source.remote.isEmpty)
}

private func lostAnswerContinuityChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "lost-answer-continuity")
    h.source.seed("a", title: "A"); await h.engine.refresh()
    // The rename reaches the origin, its answer is lost, and then the date changes elsewhere.
    h.source.lostResponses = [.network("lost")]
    h.source.beforeApply = { h.source.readErrors = offline }
    let rename = await h.engine.confirm(units: [unit("B", [TaskWrite(.setTitle("B"), taskID: h.local("a").id)])])
    h.source.edit("a") { $0.due = TaskDue(date: "2026-11-12") }
    let refused = await h.engine.undo(unitID: rename[0].id)
    try checks.check("A lost answer followed by an outside edit is not adopted as Deep Work's version",
                     refused?.status == .undoConflict && refused?.writes[0].changedOutside == true
                     && h.source.remote["a"]!.title == "B" && h.source.remote["a"]!.due == TaskDue(date: "2026-11-12"))
}

private func lostAnswerPriorityChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "lost-answer-priority")
    h.source.seed("a", title: "A"); await h.engine.refresh()
    h.source.lostResponses = [.network("lost")]
    h.source.beforeApply = { h.source.readErrors = offline }
    let rename = await h.engine.confirm(units: [unit("B", [TaskWrite(.setTitle("B"), taskID: h.local("a").id)])])
    h.source.edit("a") { $0.priority = 1 }
    let refused = await h.engine.undo(unitID: rename[0].id)
    try checks.check("A lost answer followed by an outside priority change is not adopted as Deep Work's version",
                     refused?.status == .undoConflict && h.source.remote["a"]!.title == "B" && h.source.remote["a"]!.priority == 1)
}

private func retriedUndoChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "retried-undo")
    let create = TaskWrite(.create(title: "nueva", due: nil, origin: .todoist, parent: nil))
    let createUnit = unit("Crear", [create]); await h.engine.confirm(units: [createUnit])
    let created = h.engine.store.item(id: create.taskID)!.originID
    h.source.edit(created) { $0.title = "nueva (móvil)" }
    let first = await h.engine.undo(unitID: createUnit.id)
    let move = unit("Mover", [TaskWrite(.setDue(TaskDue(date: "2026-11-12")), taskID: create.taskID)])
    await h.engine.confirm(units: [move]); await h.engine.undo(unitID: move.id)
    let retried = await h.engine.undo(unitID: createUnit.id)
    try checks.check("A retried undo stays refused after an outside edit seen while its first undo was in conflict",
                     first?.status == .undoConflict && retried?.status == .undoConflict
                     && h.source.remote[created]?.title == "nueva (móvil)")
}

private func statusTargetChecks(_ checks: Checks, _ root: URL) async throws {
    let h = try Harness(root, "status-target")
    h.source.seed("a", title: "a", labels: [TaskLabels.waiting]); h.source.edit("a") { $0.status = "Esperando" }
    await h.engine.refresh()
    // Confirmed while «Esperando»; the read before the send fails, and the status moves to «Algún día» elsewhere.
    h.source.readErrors = offline
    let clear = await h.engine.confirm(units: [unit("Quitar", [TaskWrite(.setLabel(TaskLabels.waiting, add: false), taskID: h.local("a").id)])])
    h.source.edit("a") { $0.status = "Algún día"; $0.labels = [TaskLabels.someday] }
    await h.engine.resume()
    await h.engine.undo(unitID: clear[0].id)
    try checks.check("A status reached elsewhere is a conflict, not a write of Deep Work that undo would revert",
                     h.engine.status(of: clear[0].id) == .conflict && h.source.remote["a"]!.status == "Algún día"
                     && h.source.applyCalls == 0)
}
