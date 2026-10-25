import Foundation
@testable import Sessions
import Infrastructure

func journalChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let sessions = try owner(store)
    let journal = document.historyJournal()
    let first = try change(sessions, id: "first", note: "one")
    try document.appearanceSettings().apply(.init(["appearance": .string("dark")]))
    try sessions.configure(.init(minutes: 25))
    let second = try change(sessions, id: "second", note: "two")
    try expect(try journal.pendingHistoryMutations() == [first, second], "ordered durable mutations")
    // A retried old commit must not replace the newer archive or settings.
    let old = SessionsArchive(configuration: .init(), active: nil, records: [first.after!])
    try store.commitHistory(old, mutation: first)
    try expect(try store.load().records[0].result == "two", "stable ID retry cannot roll back later edit")
    try expect(try store.load().configuration.minutes == 25, "stable ID retry cannot replace configuration")
    do {
        try journal.acknowledgeHistoryMutation(id: second.id)
        throw NSError(domain: "out of order ACK accepted", code: 1)
    } catch HistoryPersistenceFailure.outOfOrderAcknowledgement {}
    try expect(try journal.pendingHistoryMutations().count == 2, "out of order ACK retains effects")
    let conflict = SessionHistoryMutation(id: first.id, operation: .delete, before: first.before, after: nil)
    do {
        try store.commitHistory(old, mutation: conflict)
        throw NSError(domain: "conflicting ID accepted", code: 1)
    } catch HistoryPersistenceFailure.conflictingMutationID {}
    let raw = try envelope(directory)
    try expect((raw["settings"] as! [String: Any])["foreign"] != nil, "interleaved settings keep unknown values")
    try expect((raw["calendarDeletions"] as! [[String: Any]])[0]["id"] as? String == "compensation",
               "history never owns calendar compensations")
    try expect((raw["settings"] as! [String: Any])["appearance"] as? String == "dark", "appearance edit preserved")
    try expect(raw["version"] as? Int == 1, "journal remains legacy version1")
}
func reopenChecks(_ directory: URL) throws {
    let document = CompatibleDocument.open(directory: directory)
    let journal = document.historyJournal()
    let pending = try journal.pendingHistoryMutations()
    try expect(pending.map(\.id) == ["first", "second"], "crash before callback preserves pending in process reopen")
    try expect(try document.sessions().load().records[0].result == "two", "reopen archive agrees with journal")
    try journal.acknowledgeHistoryMutation(id: "first")
    try journal.acknowledgeHistoryMutation(id: "first")
    try expect(try journal.pendingHistoryMutations().map(\.id) == ["second"], "ACK idempotent and removes only first")
    try journal.acknowledgeHistoryMutation(id: "second")
    try expect(try journal.pendingHistoryMutations().isEmpty, "ACK clears pending queue")
    try expect(try envelope(directory)["sessionHistoryJournal"] == nil, "no unlimited history copy after ACK")
    try expect((try envelope(directory)["calendarDeletions"] as! [[String: Any]]).count == 1,
               "ACK never drops compensations")
}
