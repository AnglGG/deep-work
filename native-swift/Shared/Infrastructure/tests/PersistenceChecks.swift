import Foundation
import Sessions
import Infrastructure
import Contracts

func persistenceChecks(_ root: URL, _ checks: Checks) throws {
    try randomSaveChecks(root, checks)
    try schemaChecks(root, checks)
    let directory = root.appendingPathComponent("document")
    let storage = try fixtureStore(directory)
    let document = CompatibleDocument.open(directory: directory)
    try checks.expect("Canonical path resolves to one real document owner",
        document === CompatibleDocument.open(directory: directory.appendingPathComponent("../document")))
    let linked = URL(fileURLWithPath: "/private/tmp/deep-work-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: linked) }
    let first = CompatibleDocument.open(directory: linked)
    try first.appearanceSettings().apply(SettingsPatch(["appearance": .string("dark")]))
    try checks.expect("A folder that did not exist yet, under a system link, keeps one owner", first === CompatibleDocument.open(directory: linked))
    let calendar = document.calendarSettings()
    let sound = document.soundSettings()
    let appearance = document.appearanceSettings()
    let progress = document.progressSettings()
    let clock = FixtureClock()
    let sessions = try makeSessions(storage: storage, clock: clock, identify: { "document-session" })
    try calendar.apply(SettingsPatch(["calendarVisibleIDs": .array([]), "calendarID": .string("target")]))
    try sessions.configure(SessionConfiguration(minutes: 37))
    try sound.apply(SettingsPatch(["volume": .integer(7), "youtubeLibrary": .array([.object(["id": .string("kept")])])]))
    try sessions.start(objective: "Interleaved")
    try appearance.apply(SettingsPatch(["appearance": .string("dark")]))
    try progress.apply(SettingsPatch(["dailyGoalMin": .integer(120)]))
    clock.advance(3)
    try sessions.pause()
    try calendar.apply(SettingsPatch(["calendarEnabled": .bool(true)]))
    try sessions.finish()
    try sessions.updateNote(recordID: "document-session", note: "kept note")
    try checks.expect("Interleaved settings survive session transactions",
        try calendar.load()["calendarID"] == .string("target") && sound.load()["volume"] == .integer(7)
        && appearance.load()["appearance"] == .string("dark") && progress.load()["dailyGoalMin"] == .integer(120))
    try checks.expect("Intentional empty visible list survives writes", try calendar.load()["calendarVisibleIDs"] == .array([]))
    for port in [calendar as any SettingsStorage, sound, appearance, progress] {
        do {
            try port.apply(SettingsPatch(["minutes": .integer(99), "calendarID": .string("foreign")]))
            try checks.expect("Foreign patch must fail", false)
        } catch DocumentFailure.foreignSetting {
            try checks.expect("Settings capability rejects foreign writes atomically", sessions.snapshot().configuration.minutes == 37)
        }
    }
    try calendar.apply(SettingsPatch(removing: ["calendarVisibleIDs"]))
    try checks.expect("Remove differs from intentional empty list", try calendar.load()["calendarVisibleIDs"] == nil)
    try calendar.apply(SettingsPatch(["calendarVisibleIDs": .array([])]))
    // Only the entry that changes is converted and written again: what is read is always what the file says.
    var plans: [String: StoredValue] = Dictionary(uniqueKeysWithValues: (0..<5).map { n in
        ("bloque «\(n)» /ñ", .object(["priority": .bool(true), "minutes": .integer(1), "ratio": .number(0.1), "event": .object(["title": .string("Título \"\(n)\"\n"), "none": .null, "days": .array([.integer(5), .bool(false)])])]))
    })
    func inFile() throws -> StoredValue? {
        struct File: Decodable { let settings: [String: StoredValue] }
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: directory.appendingPathComponent("state.json"))).settings["calendarPlans"]
    }
    var agrees = true
    func save() throws {
        try calendar.apply(SettingsPatch(["calendarPlans": .object(plans)]))
        agrees = try agrees && calendar.load()["calendarPlans"] == .object(plans) && inFile() == .object(plans)
    }
    try save()
    // `true` and `1` are different values, and so are a missing entry and a null one.
    for (key, value) in [("priority", StoredValue.integer(1)), ("minutes", .bool(true)), ("ratio", .null)] {
        guard case .object(var plan) = plans["bloque «2» /ñ"] else { break }
        plan[key] = value; plans["bloque «2» /ñ"] = .object(plan); try save()
    }
    plans["bloque «3» /ñ"] = nil; try save()
    plans["nuevo"] = .object([:]); try save()
    try checks.expect("A changed plan is read and written as it is, among the ones that did not change", agrees)
    try documentFailureChecks(directory, document, sessions, checks)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("state.json"))) as! [String: Any]
    try checks.expect("Single document retains envelope, unknown fields and deletions",
        json["version"] as? Int == 1 && json["fixtureUnknown"] != nil && json["calendarDeletions"] != nil
        && json["active"] is NSNull && (json["sessions"] as? [Any])?.count == 1)
    try legacyDocumentChecks(root, checks)
}
