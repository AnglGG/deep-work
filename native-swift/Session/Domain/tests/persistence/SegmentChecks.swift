import Foundation
@testable import Sessions
import Infrastructure

func segmentChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let sessions = try owner(store)
    let before = sessions.records()[0]
    try sessions.historyTransaction(id: "segment-edit", operation: .editSegment, recordID: before.id,
                                    before: before, segmentIndex: 0) {
        sessions.saved[0].segments?[0].elapsedMs = 60000
    }
    let edited = sessions.records()[0]
    try sessions.historyTransaction(id: "segment-delete", operation: .deleteSegment, recordID: before.id,
                                    before: edited, segmentIndex: 0) {
        sessions.saved[0].segments = []
    }
    let deleted = sessions.records()[0]
    try sessions.historyTransaction(id: "segment-undo", operation: .undo, recordID: before.id,
                                    before: deleted, segmentIndex: 0) {
        sessions.saved[0] = edited
    }
    let pending = try document.historyJournal().pendingHistoryMutations()
    try expect(pending.map(\.operation) == [.editSegment, .deleteSegment, .undo], "segment operations ordered")
    try expect(pending.allSatisfy { $0.segmentIndex == 0 }, "segment index retained in journal")
    try expect(pending[1].before?.segments?[0].compatibilityPayload == before.segments?[0].compatibilityPayload,
               "deleted segment payload retained in durable intent")
    try expect(try owner(store).records()[0] == edited, "segment undo reload preserves value")
    let value = try exported(sessions.records()[0], store)
    let segment = (value["segments"] as! [[String: Any]])[0]
    try expect(segment["segmentDraft"] != nil && segment["extraNull"] is NSNull && segment["number"] as? Int == 7,
               "segment edit delete undo export retains extras")
    let snapshot = sessions.records()
    do {
        try sessions.historyTransaction(id: "throwing", operation: .edit, recordID: before.id,
                                        before: edited) {
            sessions.saved.removeAll()
            throw SessionFailure.invalidTransition
        }
    } catch SessionFailure.invalidTransition {}
    try expect(sessions.records() == snapshot, "throwing history rule rolls back memory")
    try expect(try document.historyJournal().pendingHistoryMutations() == pending, "throwing rule appends no journal effect")
}
func crashWrite(_ directory: URL) throws {
    try seed(directory)
    let sessions = try owner(CompatibleDocument.open(directory: directory).sessions())
    _ = try change(sessions, id: "crash-before-callback", note: "committed without callback")
    exit(0) // Terminate immediately; no history callback, ACK or graceful flush is executed.
}
func crashReopen(_ directory: URL) throws {
    let document = CompatibleDocument.open(directory: directory)
    let pending = try document.historyJournal().pendingHistoryMutations()
    try expect(pending.map(\.id) == ["crash-before-callback"], "abrupt process exit before callback retains intent")
    try expect(try document.sessions().load().records[0].result == "committed without callback",
               "abrupt process exit retains matching archive")
    try expect(pending[0].before?.compatibilityPayload != nil, "reopened intent retains full before payload")
}
