import Foundation
import Sessions
import Infrastructure

func historyChecks(_ root: URL, _ checks: Checks) throws {
    let clock = FixtureClock()
    let storage = FailingStorage(try fixtureStore(root.appendingPathComponent("history")))
    let owner = try makeSessions(storage: storage, clock: clock, identify: { "history-fixture" })
    let initialRevision = owner.recordsRevision
    try owner.start(objective: "History seam")
    clock.advance(3)
    try checks.expect("Active ticks preserve closed revision", owner.recordsRevision == initialRevision)
    try owner.finish()
    try checks.expect("Finish invalidates closed revision", owner.recordsRevision != initialRevision)
    let finishedRevision = owner.recordsRevision
    try owner.updateNote(recordID: "history-fixture", note: "  Conservada  ")
    try checks.expect("History feature updates notes through the record owner", owner.records().first?.result == "Conservada")
    try checks.expect("Note edits invalidate closed revision", owner.recordsRevision != finishedRevision)
    let editedRevision = owner.recordsRevision
    storage.fails = true
    do { try owner.undoFinish(recordID: "history-fixture"); try checks.expect("Undo persistence must fail", false) }
    catch { try checks.expect("Undo write failure retains saved record", owner.snapshot().active == nil && owner.records().count == 1) }
    storage.fails = false
    try owner.undoFinish(recordID: "history-fixture")
    try checks.expect("Undo invalidates closed revision", owner.recordsRevision != editedRevision)
    try owner.resume()
    clock.advance(2)
    try owner.finish()
    try checks.expect("Undo and resume preserve a new segment boundary", owner.records().first?.segments?.count == 2 && owner.records().first?.elapsedMs == 5000)
}
