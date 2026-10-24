import Foundation

enum SettingKeys {
    static let calendar: Set<String> = ["calendarEnabled", "calendarID", "calendarVisibleIDs", "calendarOverrides", "calendarPlans"]
    static let sound: Set<String> = ["sound", "trackID", "volume", "pauseSound", "youtubeURL", "youtubeLibrary",
        "youtubeShuffleEnabled", "youtubeIndex", "youtubeTime", "youtubeShuffle"]
}
final class ScopedSettingsStore: CalendarSettingsStorage, SoundSettingsStorage, AppearanceSettingsStorage, ProgressSettingsStorage {
    let document: CompatibleDocument
    let keys: Set<String>
    init(_ document: CompatibleDocument, keys: Set<String>) {
        self.document = document
        self.keys = keys
    }
    func load() throws -> [String: StoredValue] {
        try document.read { envelope in
            let settings = envelope["settings"] as? [String: Any] ?? [:]
            let data = try JSONSerialization.data(withJSONObject: settings.filter { keys.contains($0.key) })
            return try JSONDecoder().decode([String: StoredValue].self, from: data)
        }
    }
    func apply(_ patch: SettingsPatch) throws {
        let touched = Set(patch.values.keys).union(patch.removing)
        if let foreign = touched.subtracting(keys).sorted().first { throw DocumentFailure.foreignSetting(foreign) }
        let data = try JSONEncoder().encode(patch.values)
        let values = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        try document.transaction { envelope in
            var settings = envelope["settings"] as? [String: Any] ?? [:]
            for key in patch.removing { settings.removeValue(forKey: key) }
            settings.merge(values) { _, new in new }
            envelope["settings"] = settings
        }
    }
}
