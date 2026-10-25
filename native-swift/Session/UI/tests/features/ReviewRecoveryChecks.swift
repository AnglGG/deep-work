import Foundation
import Sessions
import Infrastructure

func reviewRecoveryChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("legacy-review")
    try FileManager.default.createDirectory(at:directory, withIntermediateDirectories:true)
    let document: [String:Any] = ["version":1, "settings":["minutes":37], "sessions":[],
        "active":["id":"review", "phase":"review", "mode":"timer", "elapsedMs":12000,
                  "targetMs":2220000, "startedAt":"2026-10-24T20:00:00.000Z",
                  "endedAt":"2026-10-24T20:00:12.000Z", "result":"Previo",
                  "reviewDraft":"  Borrador antiguo  ", "futureField":["kept":true]]]
    try JSONSerialization.data(withJSONObject:document).write(to:directory.appendingPathComponent("state.json"))
    let store = CompatibleSessionStore(directory:directory), clock = Clock()
    let sessions = try makeSessions(storage:store, clock:clock)
    try sessionLifecycle(for:sessions)!.recoverReview()
    try checks.expect("Legacy review finishes frozen time and draft", sessions.records().first?.result == "Borrador antiguo" && sessions.records().first?.elapsedMs == 12000)
    try sessions.updateNote(recordID:"review", note:"  Nota actualizada  ")
    try sessions.undoFinish(recordID:"review")
    try checks.expect("Undo replaces stale review draft", sessions.snapshot().active?.reviewDraft == "Nota actualizada")
    let reloaded = try makeSessions(storage:CompatibleSessionStore(directory:directory), clock:clock)
    try checks.expect("Review draft survives reload", reloaded.snapshot().active?.reviewDraft == "Nota actualizada")
    try reloaded.finish()
    try checks.expect("Finish after undo and reload retains updated note", reloaded.records().first?.result == "Nota actualizada")
    let saved = try JSONSerialization.jsonObject(with:Data(contentsOf:directory.appendingPathComponent("state.json"))) as! [String:Any]
    let record = (saved["sessions"] as! [[String:Any]])[0]
    try checks.expect("Recovery keeps legacy opaque fields", (record["futureField"] as? [String:Bool])?["kept"] == true)
    try checks.expect("Materialized legacy segment retains marker", (record["segments"] as? [[String:Any]])?.first?["legacyMarker"] as? Bool == true)
}
