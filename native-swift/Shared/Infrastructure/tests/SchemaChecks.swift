import Foundation
import Sessions
import Infrastructure

/// state.json written by another build: an older one (schema 1 without `readableBy`), a newer compatible one
/// and a newer incompatible one, which must be refused before reading or writing.
func schemaChecks(_ root: URL, _ checks: Checks) throws {
    func document(_ name: String, _ json: String) throws -> (URL, CompatibleDocument) {
        let directory = root.appendingPathComponent("schema-" + name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: directory.appendingPathComponent("state.json"))
        return (directory, CompatibleDocument.open(directory: directory))
    }
    func saved(_ directory: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("state.json"))) as! [String: Any]
    }
    let session = #"{"id":"old","elapsedMs":1200,"oldField":"retained"}"#

    let (old, older) = try document("older", #"{"version":1,"settings":{"minutes":30},"sessions":[\#(session)],"active":null}"#)
    let olderStore = older.sessions()
    try checks.expect("Schema 1 without readableBy is read", try olderStore.load().configuration.minutes == 30)
    try olderStore.saveConfiguration(SessionConfiguration(minutes: 31))
    let stamped = try saved(old)
    try checks.expect("Writing an old document stamps version 1 and readableBy 1",
        stamped["version"] as? Int == 1 && stamped["readableBy"] as? Int == 1)
    try checks.expect("Writing an old document keeps its sessions", (stamped["sessions"] as? [Any])?.count == 1)

    let (compatible, newer) = try document("newer-compatible",
        #"{"version":2,"readableBy":1,"settings":{"minutes":40},"sessions":[],"active":null,"futureKey":{"keep":true}}"#)
    try checks.expect("A newer document that declares readableBy 1 is read", try newer.sessions().load().configuration.minutes == 40)
    try newer.sessions().saveConfiguration(SessionConfiguration(minutes: 41))
    let kept = try saved(compatible)
    try checks.expect("Writing it keeps the newer version, readableBy and unknown keys",
        kept["version"] as? Int == 2 && kept["readableBy"] as? Int == 1 && (kept["futureKey"] as? [String: Bool]) == ["keep": true])

    let refusedJSON = #"{"version":2,"readableBy":2,"settings":{"minutes":50},"sessions":[],"active":null}"#
    let (incompatible, refused) = try document("newer-incompatible", refusedJSON)
    do {
        _ = try refused.sessions().load()
        try checks.expect("An incompatible newer document is refused", false)
    } catch let error as StateSchemaRefusal {
        try checks.expect("An incompatible newer document is refused explicitly",
            error == .newer(version: 2, readableBy: 2, supported: StateSchema.supported) && error.localizedDescription.contains("Actualiza Deep Work"))
    }
    try? refused.sessions().saveConfiguration(SessionConfiguration(minutes: 51))
    try checks.expect("A refused document is never written",
        try Data(contentsOf: incompatible.appendingPathComponent("state.json")) == Data(refusedJSON.utf8))

    let fresh = root.appendingPathComponent("schema-fresh")
    try CompatibleDocument.open(directory: fresh).sessions().saveConfiguration(SessionConfiguration(minutes: 25))
    let created = try saved(fresh)
    try checks.expect("A new document starts at the supported schema",
        created["version"] as? Int == StateSchema.supported && created["readableBy"] as? Int == 1)
}
