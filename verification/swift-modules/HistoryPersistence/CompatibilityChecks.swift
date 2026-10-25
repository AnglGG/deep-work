import Foundation
@testable import Sessions
import Infrastructure

func compatibilityChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let sessions = try owner(store)
    let original = sessions.records()[0]
    let originalJSON = try exported(original, store)
    let extras = try original.compatibilityPayload.map(json) ?? [:]
    try expect(extras["legacyMarker"] as? String == "legacy-review" && extras["reviewDraft"] == nil && original.reviewDraft == "draft",
               "Sessions reads typed reviewDraft and opaque legacyMarker without Infrastructure")
    try expect(original.compatibilityPayload != nil, "legacy record carries value payload")
    try sessions.historyTransaction(id: "edit", operation: .edit, recordID: original.id, before: original) {
        sessions.saved[0].objective = "edited"
        sessions.saved[0].quality = nil
        sessions.saved[0].interruptions = nil
        sessions.saved[0].result = nil
        sessions.saved[0].segments?[0].provisionalEnd = nil
        sessions.saved[0].segments?[0].removed = nil
    }
    let edited = sessions.records()[0]
    let value = try exported(edited, store)
    for key in ["source", "legacyMarker", "unknownObject", "scalar", "nullExtra", "listExtra"] {
        try expect(NSDictionary(dictionary: [key: value[key]!]).isEqual(to: [key: originalJSON[key]!]),
                   "export preserves record extra \(key)")
    }
    try expect(value["quality"] == nil && value["interruptions"] == nil && value["result"] == nil,
               "all optional known fields stay removed")
    let segment = (value["segments"] as! [[String: Any]])[0]
    try expect(segment["provisionalEnd"] == nil && segment["removed"] == nil, "segment optional removal")
    try expect(segment["segmentDraft"] != nil && segment["extraNull"] is NSNull && segment["number"] as? Int == 7,
               "segment object scalar list null survive export")
    try sessions.historyTransaction(id: "delete", operation: .delete, recordID: edited.id, before: edited) {
        sessions.saved.removeAll()
    }
    try expect(try store.load().records.isEmpty, "delete persists without retained raw record")
    try sessions.historyTransaction(id: "undo", operation: .undo, recordID: edited.id, before: nil) {
        sessions.saved.append(edited)
    }
    let restored = try owner(store).records()[0]
    try expect(restored == edited, "delete undo reload preserves complete records and segments")
    try expect(original.objective == "" && original.quality == 3, "snapshot copy stays independent")
    let stored = (try envelope(directory)["sessions"] as! [[String: Any]])[0]
    try expect(stored["quality"] == nil && stored["interruptions"] == nil, "raw previous cannot resurrect known fields")
    try expect(stored["compatibilityPayload"] == nil && stored["calendarSync"] == nil, "no internal wrappers in legacy JSON")
}
