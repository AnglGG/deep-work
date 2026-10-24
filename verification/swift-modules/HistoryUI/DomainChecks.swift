import Foundation
import Sessions

func domainChecks(_ root: URL, _ checks: Checks) throws {
    let store = try FixtureStore(root.appendingPathComponent("domain")), clock = Clock()
    let sessions = try makeSessions(storage: store, clock: clock)
    try seed(sessions, clock: clock)
    let original = sessions.records()[0], id = original.id
    var facts: [HistoryChange] = []
    let history = try makeSessionHistory(reading: sessions) { facts.append($0) }
    let edit = try history.edit(id: id, patch: HistoryPatch(objective: "Renombrado", note: " Nota ", kind: "deep"))
    try checks.expect("Edit by ID changes objective note and type", sessions.records()[0].objective == "Renombrado" && sessions.records()[0].result == "Nota" && sessions.records()[0].kind == "deep")
    _ = try history.undo(edit)
    try checks.expect("Undo edit restores original record", sessions.records()[0] == original)
    store.fails = true
    let factCount = facts.count
    try checks.rejects("Failed delete rolls back", { _ = try history.delete(id: id) })
    try checks.expect("Failed transaction keeps memory and emits no facts", sessions.records().count == 2 && facts.count == factCount)
    store.fails = false
    let deletion = try history.delete(id: id)
    try checks.expect("Deletion retains full record for ledger", deletion.change.before == original && deletion.change.after == nil && facts.last?.operation == .delete)
    store.fails = true
    try checks.rejects("Failed restore keeps deletion", { _ = try history.undo(deletion) })
    try checks.expect("Failed restore does not reinsert record", sessions.records().count == 1)
    store.fails = false
    _ = try history.undo(deletion)
    try checks.expect("Restoration preserves order and all known metadata", sessions.records()[0] == original)
    let restart = try makeSessions(storage: FixtureStore(root.appendingPathComponent("domain")), clock: clock)
    try checks.expect("New owner reloads confirmed history", restart.records().map(\.id) == sessions.records().map(\.id) && restart.records()[0].elapsedMs == original.elapsedMs && restart.records()[0].result == original.result)
    let before = sessions.records()[0]
    let start = before.segments![0].start, end = before.segments![0].end!
    let edited = try history.editSegment(id: id, index: 0, expected: before, start: start, end: end, objective: "Tramo")
    try checks.expect("Segment edit emits calendar fact without metadata writes", edited.change.segmentIndex == 0 && sessions.records()[0].calendarSync == before.calendarSync && sessions.records()[0].segments![0].calendarSync == before.segments![0].calendarSync)
    try checks.rejects("Stale segment edit rejected", { _ = try history.deleteSegment(id: id, index: 0, expected: before) })
    _ = try history.undo(edited)
    let removal = try history.deleteSegment(id: id, index: 0, expected: sessions.records()[0])
    try checks.expect("Segment deletion is tombstone and reduces effective time", sessions.records()[0].elapsedMs == 0 && sessions.records()[0].segments![0].removed == true)
    _ = try history.undo(removal)
    try checks.expect("Segment undo recovers exact effective time", sessions.records()[0].elapsedMs == before.elapsedMs)
    try checks.rejects("Invalid segment bounds rejected", { _ = try history.editSegment(id: id, index: 0, expected: sessions.records()[0], start: end, end: start, objective: "Invalid") })
    try sessions.start(objective: "Active segments")
    clock.now += 120000; try sessions.pause(); clock.now += 60000; try sessions.resume()
    let active = sessions.snapshot().active!
    let closed = try history.editSegment(id: active.id, index: 0, expected: active,
        start: active.segments![0].start, end: active.segments![0].end!, objective: "Renamed active")
    try checks.expect("Closed active segment edits keep session open", sessions.snapshot().active?.endedAt == nil && sessions.snapshot().active?.objective == "Renamed active")
    _ = try history.undo(closed)
    try checks.expect("Active segment undo keeps running lifecycle", sessions.snapshot().active?.phase == "running" && sessions.snapshot().active?.objective == "Active segments")
    try checks.rejects("Open segment refuses edits", { _ = try history.deleteSegment(id: active.id, index: 1, expected: sessions.snapshot().active!) })
    let stale = try history.edit(id: id, patch: HistoryPatch(note: "first"))
    _ = try history.edit(id: id, patch: HistoryPatch(note: "second"))
    try checks.rejects("Undo refuses overwriting later product edits", { _ = try history.undo(stale) })
}
