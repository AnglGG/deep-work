import Foundation
@testable import Sessions
import Infrastructure

func manualChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory), store = document.sessions()
    let clock = Clock(), sessions = try makeSessions(storage: store, clock: clock)
    let history = try makeSessionHistory(reading: sessions)
    let a = clock.now - 7200000, b = a + 3600000
    let work = ManualWork(id: "manual-stable", start: SessionTime.stamp(a), end: SessionTime.stamp(b),
        kind: "shallow", objective: "Registered work", elapsedMs: 1200000)
    let receipt = try history.register(work)
    let after = sessions.records().first { $0.id == work.id }!
    try expect(after.elapsedMs == 1200000 && after.segments?[0].elapsedMs == 1200000 && after.source == "manual", "manual effective time independent of wall interval")
    let pending = try document.historyJournal().pendingHistoryMutations()
    _ = try history.register(work)
    try expect(try document.historyJournal().pendingHistoryMutations() == pending && sessions.records().filter { $0.id == work.id }.count == 1, "identical retry adds neither journal nor record")
    do {
        _ = try history.register(ManualWork(id: work.id, start: work.start, end: work.end, kind: "deep", objective: work.objective, elapsedMs: work.elapsedMs))
        throw NSError(domain: "changed payload accepted", code: 1)
    } catch ManualWorkFailure.conflict {}
    do {
        _ = try history.register(ManualWork(id: "overlap", start: work.start, end: work.end, kind: "deep", objective: "Other", elapsedMs: 60000))
        throw NSError(domain: "overlap accepted", code: 1)
    } catch ManualWorkFailure.overlap {}
    let reopened = CompatibleDocument.open(directory: directory)
    let copy = try makeSessions(storage: reopened.sessions(), clock: clock)
    try expect(copy.records().first { $0.id == work.id }?.source == "manual" && copy.records().first { $0.id == work.id }?.elapsedMs == 1200000 && copy.records().first { $0.id == work.id }?.segments?[0].elapsedMs == 1200000, "manual source and effective time survive reopen")
    let exported = try JSONSerialization.jsonObject(with: store.exportSessionRecords(sessions.records())) as! [[String: Any]]
    try expect(exported.first { $0["id"] as? String == work.id }?["elapsedMs"] as? Double == 1200000, "manual export preserves effective time")
    let deletion = try history.undo(receipt)
    try expect(!sessions.records().contains { $0.id == work.id }, "undo manual creation removes exact identity")
    _ = try history.undo(deletion)
    try expect(sessions.records().first { $0.id == work.id } == after, "restore manual identity and metadata")
}
