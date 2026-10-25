import Foundation
@testable import Sessions
import Infrastructure

func activeChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let sessions = try owner(store)
    let closed = sessions.records()[0]
    var reopened = closed
    reopened.phase = "paused"
    reopened.endedAt = nil
    try sessions.historyTransaction(id: "saved-active", operation: .undo, recordID: closed.id, before: closed) {
        sessions.saved.removeAll()
        sessions.active = reopened
    }
    try expect(try store.load().records.isEmpty && store.load().active?.id == closed.id,
               "saved to active commits one record only")
    let before = sessions.active!
    try sessions.historyTransaction(id: "active-segment", operation: .editSegment, recordID: before.id,
                                    before: before, segmentIndex: 0) {
        sessions.active?.segments?[0].elapsedMs = 30000
    }
    let edited = sessions.active!
    try sessions.historyTransaction(id: "undo-active", operation: .undo, recordID: edited.id,
                                    before: edited, segmentIndex: 0) { sessions.active = before }
    try expect(try store.load().active == before, "undoActive restores full active record")
    let pending = try document.historyJournal().pendingHistoryMutations()
    try expect(pending.last?.before == edited && pending.last?.after == before,
               "undoActive journals actual current before/after")
    try expect(pending.last?.after?.reviewDraft == "draft" && pending.last?.after?.compatibilityPayload != nil,
               "active undo keeps typed draft and unknown metadata")
    do {
        try sessions.historyTransaction(id: "duplicate", operation: .undo, recordID: before.id, before: before) {
            sessions.saved.append(before)
        }
        throw NSError(domain: "duplicate ID accepted", code: 1)
    } catch HistoryPersistenceFailure.invalidMutation {}
    try expect(sessions.saved.isEmpty && sessions.active == before, "duplicate active/archive ID rolls back memory")
    try expect(try document.historyJournal().pendingHistoryMutations() == pending, "duplicate ID adds no journal")
    do {
        try sessions.historyTransaction(id: "stale", operation: .edit, recordID: before.id, before: edited) {
            sessions.active?.objective = "stale overwrite"
        }
        throw NSError(domain: "stale active before accepted", code: 1)
    } catch HistoryPersistenceFailure.staleRecord {}
    try expect(try store.load().active == before, "stale before cannot change disk")
    // Duplicate protection is also enforced at the storage boundary.
    let badArchive = SessionsArchive(configuration: sessions.configuration, active: before, records: [before])
    let bad = SessionHistoryMutation(id: "bad", operation: .undo, before: before, after: before)
    do {
        try store.commitHistory(badArchive, mutation: bad)
        throw NSError(domain: "storage duplicate accepted", code: 1)
    } catch HistoryPersistenceFailure.invalidMutation {}
    try expect(try store.load().records.isEmpty, "storage rejects duplicate ID across active/history")
}
