import Foundation
@testable import Sessions
import Infrastructure

final class OrdinaryStorage: SessionStorage {
    let initial: SessionsArchive
    var writes = 0
    init(_ archive: SessionsArchive) { initial = archive }
    func load() throws -> SessionsArchive { initial }
    func save(_ archive: SessionsArchive) throws { writes += 1 }
}
func capabilityChecks(_ directory: URL) throws {
    try seed(directory)
    let store = CompatibleDocument.open(directory: directory).sessions()
    let ordinary = OrdinaryStorage(try store.load())
    let sessions = try owner(ordinary)
    do {
        _ = try change(sessions, id: "unsupported", note: "lost effect")
        throw NSError(domain: "ordinary storage accepted", code: 1)
    } catch HistoryPersistenceFailure.durableStorageRequired {}
    try expect(ordinary.writes == 0 && sessions.records()[0].result == "old", "missing durable port fails before mutation/save")
    // Brand-new Sessions records have empty payloads; matching must tolerate normalization at disk boundary.
    let real = try owner(store)
    try real.start(objective: "fresh")
    try real.finish()
    let id = real.records()[0].id
    let before = real.records()[0]
    try real.historyTransaction(id: "fresh-edit", operation: .edit, recordID: id, before: before) {
        real.saved[0].objective = "fresh edited"
    }
    try expect(try store.load().records[0].objective == "fresh edited", "durable edit of new record tolerates codec defaults")
}
