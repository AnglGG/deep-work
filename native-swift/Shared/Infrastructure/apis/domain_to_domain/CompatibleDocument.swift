import Foundation

// One live owner per canonical path. Ports retain it; no port caches an envelope.
public final class CompatibleDocument {
    private static let registryLock = NSLock()
    private static var registry: [String: WeakDocument] = [:]
    private let lock = NSLock()
    private let store: StateStore
    private var envelope: [String: Any]?
    private init(directory: URL) { store = StateStore(directory: directory) }
    public static func open(directory: URL) -> CompatibleDocument {
        // Foundation only resolves links of a path that exists: created now, its later opens find this same owner instead
        // of a second one that would write over it.
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let directory = directory.standardizedFileURL.resolvingSymlinksInPath()
        registryLock.lock()
        defer { registryLock.unlock() }
        registry = registry.filter { $0.value.value != nil }
        if let owner = registry[directory.path]?.value { return owner }
        let owner = CompatibleDocument(directory: directory)
        registry[directory.path] = WeakDocument(owner)
        return owner
    }
    private func loaded() throws -> [String: Any] {
        if let envelope { return envelope }
        guard let text = try store.loadJSON() else {
            let initial: [String: Any] = [StateSchema.versionKey: StateSchema.supported, StateSchema.readableByKey: 1,
                                          "settings": [:], "sessions": [], "active": NSNull()]
            envelope = initial
            return initial
        }
        guard var value = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        else { throw DocumentFailure.invalidEnvelope }
        try StateSchema.check(value) // a newer, incompatible document is refused before anything reads or writes it
        // Taken out of the parser's objects once, not again on every read and every save.
        if let sessions = value["sessions"] as? [[String: Any]] { value["sessions"] = sessions }
        if let settings = value["settings"] as? [String: Any] { value["settings"] = settings }
        envelope = value
        return value
    }
    func read<T>(_ body: ([String: Any]) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(loaded())
    }
    func transaction(_ change: (inout [String: Any]) throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        var next = try loaded()
        try change(&next)
        StateSchema.stamp(&next)
        try store.write(next)
        envelope = next // Publish only after the atomic write acknowledges success.
    }
    public func sessions() -> CompatibleSessionStore { CompatibleSessionStore(document: self) }
    public func calendarSettings() -> any CalendarSettingsStorage { ScopedSettingsStore(self, keys: SettingKeys.calendar) }
    public func soundSettings() -> any SoundSettingsStorage { ScopedSettingsStore(self, keys: SettingKeys.sound) }
    public func appearanceSettings() -> any AppearanceSettingsStorage { ScopedSettingsStore(self, keys: ["appearance"]) }
    public func progressSettings() -> any ProgressSettingsStorage { ScopedSettingsStore(self, keys: ["dailyGoalMin", "objectivePeriod"]) }
}
private final class WeakDocument {
    weak var value: CompatibleDocument?
    init(_ value: CompatibleDocument) { self.value = value }
}
