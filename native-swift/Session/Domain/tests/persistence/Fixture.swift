import Foundation
@testable import Sessions
import Infrastructure
import HistoryPersistence

struct Clock: SessionClock { let now: Double = 1_760_000_000_000 }
var checks: [[String: Any]] = []
func expect(_ condition: @autoclosure () throws -> Bool, _ name: String) throws {
    guard try condition() else { throw NSError(domain: name, code: 1) }
    checks.append(["name": name, "passed": true])
}
func json(_ data: Data) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: data) as! [String: Any]
}
func envelope(_ directory: URL) throws -> [String: Any] {
    try json(Data(contentsOf: directory.appendingPathComponent("state.json")))
}
func seed(_ directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let record: [String: Any] = ["id": "legacy", "elapsedMs": 90000, "quality": 3,
        "interruptions": 4, "result": "old", "reviewDraft": "draft", "unknownObject": ["note": "draft", "list": [1, NSNull(), true]],
        "source": ["foreign": true], "legacyMarker": "legacy-review", "scalar": 42, "nullExtra": NSNull(), "listExtra": ["x", "y"],
        "segments": [["start": "2026-10-24T10:00:00.000Z", "end": "2026-10-24T10:01:30.000Z",
            "elapsedMs": 90000, "provisionalEnd": "old", "removed": true,
            "segmentDraft": ["list": [false, NSNull()]], "extraNull": NSNull(), "number": 7]]]
    let raw: [String: Any] = ["version": 1, "settings": ["foreign": ["keep": true]],
        "active": NSNull(), "sessions": [record], "calendarDeletions": [["id": "compensation"]]]
    try JSONSerialization.data(withJSONObject: raw).write(to: directory.appendingPathComponent("state.json"))
}
func owner(_ store: any SessionStorage) throws -> ActiveSessions {
    try makeSessions(storage: store, clock: Clock()) as! ActiveSessions
}
func exported(_ record: SessionRecord, _ store: CompatibleSessionStore) throws -> [String: Any] {
    let data = try exportHistory([record], using: store)
    return (try JSONSerialization.jsonObject(with: data) as! [[String: Any]])[0]
}
func change(_ sessions: ActiveSessions, id: String, note: String) throws -> SessionHistoryMutation {
    let before = sessions.saved[0]
    return try sessions.historyTransaction(id: id, operation: .edit, recordID: before.id, before: before) {
        sessions.saved[0].result = note
    }
}
