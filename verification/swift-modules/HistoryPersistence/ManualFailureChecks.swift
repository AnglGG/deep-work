import Foundation
@testable import Sessions
import Infrastructure

private final class ManualClock: SessionClock { var now = 1_760_000_000_000.0 }
func manualFailureChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory), store = document.sessions(), clock = ManualClock()
    let sessions = try makeSessions(storage: store, clock: clock), history = try makeSessionHistory(reading: sessions)
    let work = ManualWork(id:"retry-failed",start:SessionTime.stamp(clock.now-3600000),end:SessionTime.stamp(clock.now-1800000),kind:"deep",objective:"Past work",elapsedMs:600000)
    let file = directory.appendingPathComponent("state.json"), backup = directory.appendingPathComponent("backup.json")
    let previous = sessions.records(), bytes = try Data(contentsOf:file)
    try FileManager.default.moveItem(at:file,to:backup)
    try FileManager.default.createDirectory(at:file,withIntermediateDirectories:false)
    do { _ = try history.register(work); throw NSError(domain:"manual disk failure accepted",code:1) }
    catch { try expect(sessions.records() == previous, "manual disk failure rolls owner memory back") }
    try expect(try document.historyJournal().pendingHistoryMutations().isEmpty && Data(contentsOf:backup) == bytes, "failed manual commit creates no ghost journal or disk partial")
    try FileManager.default.removeItem(at:file); try FileManager.default.moveItem(at:backup,to:file)
    _ = try history.register(work); _ = try history.register(work)
    try expect(try document.historyJournal().pendingHistoryMutations().count == 1, "retry after disk failure writes one durable intent")
    try sessions.start(objective:"Active work"); clock.now += 300000
    let active = sessions.snapshot().active
    do {
        _ = try history.register(ManualWork(id:"active-overlap",start:SessionTime.stamp(clock.now-180000),end:SessionTime.stamp(clock.now),kind:"shallow",objective:"Overlap",elapsedMs:60000))
        throw NSError(domain:"active overlap accepted",code:1)
    } catch ManualWorkFailure.overlap {}
    try expect(sessions.snapshot().active == active, "active overlap rejects without altering active identity or checkpoints")
    let staleOwner = try makeSessions(storage:store,clock:clock), staleHistory = try makeSessionHistory(reading:staleOwner)
    try sessions.pause()
    do {
        _ = try staleHistory.register(ManualWork(id:"stale",start:SessionTime.stamp(clock.now-7200000),end:SessionTime.stamp(clock.now-5400000),kind:"shallow",objective:"Stale",elapsedMs:60000))
        throw NSError(domain:"stale full archive accepted",code:1)
    } catch HistoryPersistenceFailure.staleRecord {}
    try expect(try store.load().active?.phase == "paused" && !store.load().records.contains { $0.id == "stale" }, "manual commit lock retains competing active update")
}
