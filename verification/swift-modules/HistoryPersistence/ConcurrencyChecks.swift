import Foundation
@testable import Sessions
import Infrastructure

final class InterleavingStorage: SessionHistoryStorage {
    let store: CompatibleSessionStore
    var interleave: (() throws -> Void)?
    var observedBaseline: SessionRecord?
    init(_ store: CompatibleSessionStore) { self.store = store }
    func load() throws -> SessionsArchive { try store.load() }
    func save(_ archive: SessionsArchive) throws { try store.save(archive) }
    func commitHistory(_ archive: SessionsArchive, mutation: SessionHistoryMutation,
                       expectedBefore: SessionRecord?) throws {
        observedBaseline = expectedBefore
        let action = interleave
        interleave = nil
        try action?() // A real confirmed write after the owner captured its baseline.
        try store.commitHistory(archive, mutation: mutation, expectedBefore: expectedBefore)
    }
}
func concurrencyChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let racing = InterleavingStorage(store)
    let sessions = try owner(racing)
    let before = sessions.records()[0]
    racing.interleave = {
        let archive = try store.load()
        var records = archive.records
        records[0].objective = "confirmed interleaved writer"
        try store.save(.init(configuration: archive.configuration, active: archive.active, records: records))
    }
    do {
        try sessions.historyTransaction(id: "race", operation: .edit, recordID: before.id, before: before) {
            sessions.saved[0].objective = "must not overwrite writer"
        }
        throw NSError(domain: "interleaved writer accepted stale baseline", code: 1)
    } catch HistoryPersistenceFailure.staleRecord {}
    try expect(racing.observedBaseline == before, "baseline captured before closure and interleaved write")
    try expect(sessions.records() == [before], "interleaved conflict rolls back owner memory")
    try expect(try store.load().records[0].objective == "confirmed interleaved writer",
               "lock revalidation preserves confirmed competing write")
    try expect(try document.historyJournal().pendingHistoryMutations().isEmpty, "interleaved conflict creates zero journal effects")
    let disk = (try envelope(directory)["sessions"] as! [[String: Any]])[0]
    try expect(disk["objective"] as? String == "confirmed interleaved writer", "conflicting archive never published to file")
    let refreshed = try owner(racing)
    racing.interleave = { try document.appearanceSettings().apply(.init(["appearance": .string("dark")])) }
    _ = try change(refreshed, id: "settings-race", note: "merged safely")
    try expect(try document.appearanceSettings().load()["appearance"] == .string("dark"),
               "unrelated setting committed after baseline merges safely")
    try expect(try document.historyJournal().pendingHistoryMutations().map(\.id) == ["settings-race"],
               "only successful interleaved transaction produces intent")
}
