import Contracts
import Foundation
@testable import Infrastructure
import Sessions

/// Hundreds of changes in any order, always the same for a seed. A save reuses the text of what nobody touched, so after each
/// one the file is compared with what a store that remembers nothing would write, with what was asked for and with a reopening.
func randomSaveChecks(_ root: URL, _ checks: Checks) throws {
    for seed in [1, 2, 3] as [UInt64] {
        let run = try RandomSaves(root.appendingPathComponent("random-\(seed)"), seed: seed)
        for step in 1...250 {
            let change = try run.change()
            if let problem = try run.problem() { throw NSError(domain: "Seed \(seed), step \(step), \(change): \(problem)", code: 1) }
        }
        try checks.expect("Any mix of changes writes what a store without memory would (seed \(seed), \(run.done.count) kinds of change)", run.done.count == RandomSaves.kinds)
    }
}

private final class RandomSaves {
    static let kinds = 13
    private(set) var done = Set<String>()
    private let folder: URL, file: URL, document: CompatibleDocument, clock = FixtureClock()
    private let calendar: any CalendarSettingsStorage, sound: any SoundSettingsStorage, storage: CompatibleSessionStore, sessions: any SessionsAPI
    private var state: UInt64
    /// What was asked for, kept apart from the document.
    private var calendarSettings: [String: StoredValue], soundSettings: [String: StoredValue], deletions: [StoredValue]
    /// Text no version of ours writes, and has to stay where it was.
    private var stranger = "true"
    private static let entries = ["bloque/uno", "bloque", "uno", "/", "«ñandú» á", "a\"b\\c", "", "línea\nnueva", "🙂", "1"]

    init(_ folder: URL, seed: UInt64) throws {
        self.folder = folder; state = seed; file = folder.appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // As an older or a newer version left it: keys of ours beside others, at every depth, and settings whose names hold a «/».
        try Data(#"""
        {"version":1,"readableBy":1,"futuro":{"año":[1,true,1.5,null,"a/b"]},"active":null,"calendarDeletions":[{"id":"antes"}],
        "settings":{"minutes":45,"desconocido/uno":{"x":true},"desconocido":{"uno":{"x":1}},"calendarEnabled":true,
          "calendarPlans":{"bloque/uno":{"priority":true,"futuro":{"n":1}},"bloque":{"priority":1}},"youtubeLibrary":[{"id":"a/b"}]},
        "sessions":[{"id":"vieja/1","phase":"finished","mode":"timer","kind":"deep","objective":"Año nuevo","targetMs":1000,"elapsedMs":1000,"audioPaused":false,
          "startedAt":"2026-01-01T10:00:00.000Z","endedAt":"2026-01-01T10:00:01.000Z","since":null,"futuro":true,
          "segments":[{"start":"2026-01-01T10:00:00.000Z","end":"2026-01-01T10:00:01.000Z","elapsedMs":1000,"futuro":{"n":1}}]}]}
        """#.utf8).write(to: file)
        document = CompatibleDocument.open(directory: folder)
        calendar = document.calendarSettings(); sound = document.soundSettings(); storage = document.sessions()
        var made = 0
        sessions = try makeSessions(storage: storage, clock: clock, identify: { made += 1; return "sesión/\(made)" })
        calendarSettings = try calendar.load(); soundSettings = try sound.load(); deletions = try document.calendarDeletions().loadDeletions()
        try document.transaction { _ in } // From here on the file is written by us.
    }

    // MARK: Changes

    func change() throws -> String {
        let name: String
        switch next(14) {
        case 0: name = "a plan changes"; edit { $0[Self.entries[next(10)]] = value(3) }
        case 1: name = "a plan leaves"; edit { $0[Self.entries[next(10)]] = nil }
        case 2: name = "true for 1 and back"; edit { plans in plans = plans.mapValues(swapped) }
        // Equal, but not one object of the document: written again or not, the text is the same.
        case 3: name = "the same again"; edit { $0 = $0 }
        case 4:
            name = "plans leave and come back"
            let before = calendarSettings["calendarPlans"]
            calendarSettings["calendarPlans"] = nil; try calendar.apply(SettingsPatch(removing: ["calendarPlans"]))
            if let problem = try problem() { throw NSError(domain: "without plans: " + problem, code: 1) }
            calendarSettings["calendarPlans"] = before
        case 5: name = "loose settings"; calendarSettings["calendarOverrides"] = value(2); calendarSettings["calendarVisibleIDs"] = .array((0..<next(4)).map { _ in value(0) })
        case 6:
            name = "another owner's settings"; soundSettings["volume"] = value(0); soundSettings["youtubeShuffle"] = value(2)
            try sound.apply(SettingsPatch(soundSettings))
        case 7, 8:
            name = "the session goes on"; clock.advance(Double(1 + next(400)))
            if let active = sessions.snapshot().active, active.phase != "finished" {
                switch next(3) { case 0: try sessions.finish(); case 1: if active.phase == "running" { try sessions.pause() } else { try sessions.resume() }; default: try sessions.checkpoint() }
            } else { try sessions.start(objective: Self.entries[next(10)]) }
        case 9:
            name = "a note on an old one"
            if let record = sessions.records().first(where: { _ in next(2) == 0 }) { try sessions.updateNote(recordID: record.id, note: Self.entries[next(10)]) }
        case 10: name = "a pending effect is done"; if let effect = try document.pendingSessionEffects().first { try document.acknowledgeSessionEffect(effect) }
        case 11:
            name = "deletions"; deletions = (0..<next(3)).map { _ in value(1) }
            try document.calendarDeletions().saveDeletions(deletions)
        case 12:
            // In a setting of nobody and at the top, changed in place under the same names.
            name = "what we do not know changes"; stranger = ["true", "1", "1.5", "null", "\"ñ/\""][next(5)]
            let object = try JSONSerialization.jsonObject(with: Data(stranger.utf8), options: .fragmentsAllowed)
            try document.transaction { envelope in
                var settings = envelope["settings"] as! [String: Any], unknown = settings["desconocido"] as! [String: Any]
                unknown["dos"] = object; settings["desconocido"] = unknown
                envelope["settings"] = settings; envelope["dos"] = object
            }
        default: name = "a save fails half way"; try fail()
        }
        if calendarSettings != (try calendar.load()) {
            // Half of the time, only the settings that change; the other half, all of them.
            let now = try calendar.load(), some = next(2) == 0 ? calendarSettings : calendarSettings.filter { now[$0.key] != $0.value }
            try calendar.apply(SettingsPatch(some))
        } else if name == "the same again" { try calendar.apply(SettingsPatch(calendarSettings)) }
        done.insert(name)
        return name
    }
    /// The disk refuses it, or something later in the document has no JSON: nothing changes, and the next save is whole.
    private func fail() throws {
        let before = try Data(contentsOf: file)
        var refused = 0
        do {
            try document.transaction { envelope in
                var settings = envelope["settings"] as! [String: Any], plans = settings["calendarPlans"] as? [String: Any] ?? [:]
                plans["bloque"] = ["perdido": true]; settings["calendarPlans"] = plans
                settings["zzz"] = Double.nan; envelope["settings"] = settings
            }
        } catch { refused += 1 }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        do { try calendar.apply(SettingsPatch(["calendarPlans": .object(["bloque": .string("perdido")])])) } catch { refused += 1 }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        guard refused == 2, try Data(contentsOf: file) == before else { throw NSError(domain: "a save that had to fail did not", code: 1) }
        edit { $0["bloque"] = value(2) }
    }
    private func edit(_ body: (inout [String: StoredValue]) -> Void) {
        var plans: [String: StoredValue] = [:]
        if case .object(let known)? = calendarSettings["calendarPlans"] { plans = known }
        body(&plans); calendarSettings["calendarPlans"] = .object(plans)
    }

    // MARK: What has to be true after each one

    /// nil: all of it is.
    func problem() throws -> String? {
        let written = try Data(contentsOf: file), envelope = try document.read { $0 }
        guard written == (try EnvelopeText().data(envelope)) else { return "the file is not what a store without memory writes" }
        guard try Self.text(JSONSerialization.jsonObject(with: written)) == Self.text(envelope) else { return "the file is not what the document has in memory" }
        guard try calendar.load() == calendarSettings, try sound.load() == soundSettings else { return "the settings read are not the ones asked for" }
        // Another folder, so another owner: nothing is remembered from this one but the sessions already decoded.
        let copy = folder.appendingPathComponent("copia")
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        try written.write(to: copy.appendingPathComponent("state.json"))
        let again = CompatibleDocument.open(directory: copy)
        guard try again.calendarSettings().load() == calendarSettings, try again.soundSettings().load() == soundSettings,
              try again.calendarDeletions().loadDeletions() == deletions, try again.pendingSessionEffects() == document.pendingSessionEffects() else { return "reopening gives other settings" }
        let archive = try again.sessions().load()
        guard try archive.records.map(Self.text) == sessions.records().map(Self.text), try archive.active.map(Self.text) == sessions.snapshot().active.map(Self.text) else { return "reopening gives other sessions" }
        return strangers(try JSONSerialization.jsonObject(with: written) as! [String: Any])
    }
    private func strangers(_ file: [String: Any]) -> String? {
        let settings = file["settings"] as! [String: Any], old = (file["sessions"] as! [[String: Any]]).first { $0["id"] as? String == "vieja/1" }!
        let changed = [(settings["desconocido"] as! [String: Any])["dos"], file["dos"]].map { $0.map { Self.text($0) } ?? "true" }
        guard Self.text(file["futuro"]!) == #"{"año":[1,true,1.5,null,"a/b"]}"#, Self.text(settings["desconocido/uno"]!) == #"{"x":true}"#,
              Self.text((settings["desconocido"] as! [String: Any])["uno"]!) == #"{"x":1}"#, Self.text(old["futuro"]!) == "true", changed == [stranger, stranger],
              Self.text((old["segments"] as! [[String: Any]])[0]["futuro"]!) == #"{"n":1}"# else { return "something of another version changed" }
        return nil
    }
    /// A record as it would be stored: one just made and one read back say «nothing else» in two ways.
    private static func text(_ record: SessionRecord) throws -> String { try text(SessionJSON.encode(record, previous: [:])) }
    /// JSON told apart value by value, `true` from `1` too, without the writer under test.
    private static func text(_ value: Any) -> String {
        switch value {
        case let value as [String: Any]: "{" + value.sorted { $0.key < $1.key }.map { "\"\($0.key)\":" + text($0.value) }.joined(separator: ",") + "}"
        case let value as [Any]: "[" + value.map(text).joined(separator: ",") + "]"
        case let value as NSNumber: CFGetTypeID(value) == CFBooleanGetTypeID() ? (value.boolValue ? "true" : "false") : "\(value)"
        case let value as String: "\"\(value)\""
        default: "null"
        }
    }

    // MARK: Values

    /// SplitMix64.
    private func next(_ limit: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((z ^ (z >> 31)) % UInt64(limit))
    }
    private func value(_ depth: Int) -> StoredValue {
        switch next(depth > 0 ? 9 : 7) {
        case 0: .bool(true)
        case 1: .integer(1)
        case 2: .bool(false)
        case 3: .integer([0, -7, 1_792_872_000_000, .max][next(4)])
        case 4: .number([0.1, -2.5, 230.632775321, 1e-7][next(4)])
        case 5: .string(Self.entries[next(10)])
        case 6: .null
        case 7: .array((0..<next(4)).map { _ in value(depth - 1) })
        default: .object(Dictionary((0..<next(5)).map { _ in (Self.entries[next(10)], value(depth - 1)) }, uniquingKeysWith: { $1 }))
        }
    }
    private func swapped(_ value: StoredValue) -> StoredValue {
        switch value {
        case .bool(true): .integer(1)
        case .integer(1): .bool(true)
        case .array(let values): .array(values.map(swapped))
        case .object(let values): .object(values.mapValues(swapped))
        default: value
        }
    }
}
