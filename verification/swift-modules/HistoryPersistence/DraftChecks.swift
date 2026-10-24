import Foundation
@testable import Sessions
import Infrastructure

func draftChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let sessions = try owner(store)
    let original = sessions.records()[0]
    try expect(original.reviewDraft == "draft", "legacy draft decoded to Sessions typed field")
    let deleted = try sessions.historyTransaction(id: "draft-delete", operation: .delete,
                                                 recordID: original.id, before: original) {
        sessions.saved.removeAll()
    }
    try sessions.historyTransaction(id: "draft-restore", operation: .undo, recordID: original.id, before: nil) {
        sessions.saved = [deleted.before!]
    }
    try expect(try owner(store).records()[0].reviewDraft == "draft", "typed draft survives delete undo reload")
    let before = sessions.saved[0]
    try sessions.historyTransaction(id: "draft-clear", operation: .edit, recordID: before.id, before: before) {
        sessions.saved[0].reviewDraft = nil
        var extras = try before.compatibilityPayload.map(json) ?? [:]
        // Old serialized opaque snapshots may still contain now-known attributes.
        extras["reviewDraft"] = "must not resurrect"
        extras["quality"] = 99
        extras["calendarPending"] = true
        sessions.saved[0].quality = nil
        sessions.saved[0].compatibilityPayload = try JSONSerialization.data(withJSONObject: extras)
    }
    let value = try exported(sessions.saved[0], store)
    try expect(value["reviewDraft"] == nil && value["quality"] == nil && value["calendarPending"] == nil,
               "known keys filtered from old opaque payload and previous raw")
    try expect(value["legacyMarker"] as? String == "legacy-review", "clearing known draft keeps unknown extras")
    try expect(try owner(store).records()[0].reviewDraft == nil, "explicit draft clear survives reload")
    let raw = (try envelope(directory)["sessions"] as! [[String: Any]])[0]
    try expect(raw["reviewDraft"] == nil, "explicit draft clear does not resurrect on disk")
}
