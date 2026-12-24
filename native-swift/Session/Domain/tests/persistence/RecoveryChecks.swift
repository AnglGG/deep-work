import Foundation
@testable import Sessions
import Infrastructure

func recoveryChecks(_ directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = CompatibleDocument.open(directory: directory).sessions()
    let initial = try owner(store)
    try initial.start(objective: "running before process close")
    let recovered = try owner(store)
    let before = recovered.active!
    try expect(before.phase == "paused" && (try store.load().active?.phase) == "running",
               "B1 recovery has logical paused snapshot before persisted update")
    let counted = SessionTime.milliseconds(before.checkpointAt)
    try expect(initial.cutShort == nil && counted != nil && recovered.cutShort == counted, "a session cut short says until when it counted")
    try recovered.historyTransaction(id: "recovered-history", operation: .editSegment,
                                    recordID: before.id, before: before, segmentIndex: 0) {
        recovered.active?.objective = "edited after recovery"
    }
    try expect(try store.load().active?.objective == "edited after recovery", "history edits recovered active without stale failure")
    let journal = CompatibleDocument.open(directory: directory).historyJournal()
    try expect(try journal.pendingHistoryMutations()[0].before == before,
               "journal before is actual recovered owner snapshot")
}
