import Foundation
import Sessions
import Infrastructure
import Contracts

func persistenceRestorationChecks(_ root: URL, _ checks: Checks) throws {
    let document = CompatibleDocument.open(directory: root.appendingPathComponent("document"))
    let restored = try makeSessions(storage: document.sessions(), clock: FixtureClock())
    try checks.expect("Fresh process restores interleaved session and settings",
        restored.records().first?.result == "kept note" && restored.records().first?.elapsedMs == 3000
        && restored.snapshot().configuration.minutes == 38 && restored.snapshot().active == nil
        && (try document.soundSettings().load()["volume"]) == .integer(8)
        && (try document.appearanceSettings().load()["appearance"]) == .string("dark"))
}
func legacyDocumentChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("old-document")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("state.json")
    let old = """
    {"version":1,"settings":{"unknown":{"x":[true,null,2]},"minutes":25},
    "sessions":[{"id":"old","elapsedMs":1200,"oldField":"retained"}],
    "active":null,"calendarDeletions":[{"id":"old-delete"}],"unknownRoot":42}
    """
    try Data(old.utf8).write(to: file)
    let document = CompatibleDocument.open(directory: directory)
    try document.soundSettings().apply(SettingsPatch(["volume": .integer(4)]))
    let owner = try makeSessions(storage: document.sessions(), clock: FixtureClock())
    try checks.expect("Old record defaults restore without erasing fields", owner.records().first?.kind == "deep" && owner.records().first?.elapsedMs == 1200)
    try owner.configure(SessionConfiguration(minutes: 26))
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    try checks.expect("Old and unknown JSON remains compatible after settings-first save",
        (json["sessions"] as? [[String: Any]])?.first?["oldField"] as? String == "retained"
        && (json["settings"] as? [String: Any])?["unknown"] != nil && json["unknownRoot"] as? Int == 42)
    let brokenDirectory = root.appendingPathComponent("broken-document")
    try FileManager.default.createDirectory(at: brokenDirectory, withIntermediateDirectories: true)
    let brokenFile = brokenDirectory.appendingPathComponent("state.json")
    try Data("{".utf8).write(to: brokenFile)
    let broken = CompatibleDocument.open(directory: brokenDirectory)
    do {
        _ = try broken.soundSettings().load()
        try checks.expect("Unreadable document must fail", false)
    } catch {
        try checks.expect("Read failure preserves original and backup",
            try Data(contentsOf: brokenFile) == Data("{".utf8)
            && FileManager.default.contentsOfDirectory(atPath: brokenDirectory.path).contains { $0.hasPrefix("state-unreadable-") })
    }
    try Data(old.utf8).write(to: brokenFile)
    try checks.expect("Read failure does not cache an empty envelope", try broken.sessions().load().records.count == 1)
    let empty = CompatibleDocument.open(directory: root.appendingPathComponent("new-document"))
    try empty.appearanceSettings().apply(SettingsPatch(["appearance": .string("system")]))
    try checks.expect("Settings-first write creates valid fresh envelope", try empty.sessions().load().records.isEmpty)
}
