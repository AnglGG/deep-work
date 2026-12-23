import Foundation

enum SettingKeys {
    static let calendar: Set<String> = ["calendarEnabled", "calendarID", "calendarVisibleIDs", "calendarOverrides", "calendarPlans"]
    static let sound: Set<String> = ["sound", "trackID", "volume", "pauseSound", "youtubeURL", "youtubeLibrary",
        "youtubeShuffleEnabled", "youtubeIndex", "youtubeTime", "youtubeShuffle"]
}
final class ScopedSettingsStore: CalendarSettingsStorage, SoundSettingsStorage, AppearanceSettingsStorage, ProgressSettingsStorage {
    let document: CompatibleDocument
    let keys: Set<String>
    /// The last ones read, as the document has them (only touched while it is locked). A value is always read from its object.
    private var read: [String: (object: Any, value: StoredValue)] = [:]
    init(_ document: CompatibleDocument, keys: Set<String>) {
        self.document = document
        self.keys = keys
    }
    func load() throws -> [String: StoredValue] {
        try document.read { envelope in
            let settings = (envelope["settings"] as? [String: Any] ?? [:]).filter { keys.contains($0.key) }
            // Read after every change of any of them: only the ones that did change are decoded again.
            var next: [String: (object: Any, value: StoredValue)] = [:]
            for (key, object) in settings {
                next[key] = (object, try SettingJSON.value(object, known: read[key]))
            }
            read = next
            return next.mapValues(\.value)
        }
    }
    func apply(_ patch: SettingsPatch) throws {
        let touched = Set(patch.values.keys).union(patch.removing)
        if let foreign = touched.subtracting(keys).sorted().first { throw DocumentFailure.foreignSetting(foreign) }
        try document.transaction { envelope in
            var settings = envelope["settings"] as? [String: Any] ?? [:]
            for key in patch.removing { settings.removeValue(forKey: key) }
            for (key, value) in patch.values { settings[key] = try SettingJSON.object(value, known: read[key]) }
            envelope["settings"] = settings
        }
    }
}

/// Settings to JSON objects and back. A gesture changes one planned block among all of them: what is still the same as in
/// `known` (an object and the value read from it) is that object or that value again, and only the rest is converted.
enum SettingJSON {
    typealias Known = (object: Any, value: StoredValue)
    static func object(_ value: StoredValue, known: Known? = nil) throws -> Any {
        if let known, known.value == value { return known.object }
        switch value {
        case .null: return NSNull()
        case .bool(let value): return NSNumber(value: value)
        case .integer(let value): return NSNumber(value: value)
        case .number(let value):
            guard value.isFinite else { throw DocumentFailure.invalidEnvelope }
            return NSNumber(value: value)
        case .string(let value): return value
        case .array(let values): return try values.map { try object($0) }
        case .object(let values):
            let known = known.flatMap(members)
            var result: [String: Any] = [:]
            for (key, value) in values { result[key] = try object(value, known: known?(key)) }
            return result
        }
    }
    static func value(_ object: Any, known: Known? = nil) throws -> StoredValue {
        if let known, SessionJSON.untouched(known.object, object) { return known.value }
        switch object {
        case is NSNull: return .null
        case let text as String: return .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            return Int64(exactly: number).map(StoredValue.integer) ?? .number(number.doubleValue)
        case let values as [String: Any]:
            let known = known.flatMap(members)
            var result: [String: StoredValue] = [:]
            for (key, object) in values { result[key] = try value(object, known: known?(key)) }
            return .object(result)
        case let values as [Any]: return .array(try values.map { try value($0) })
        default: throw DocumentFailure.invalidEnvelope
        }
    }
    private static func members(_ known: Known) -> ((String) -> Known?)? {
        guard case .object(let values) = known.value, let objects = known.object as? [String: Any] else { return nil }
        return { key in objects[key].flatMap { object in values[key].map { (object, $0) } } }
    }
}
