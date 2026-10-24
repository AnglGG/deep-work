import Foundation

public struct SettingsPatch: Sendable {
    public let values: [String: StoredValue]
    public let removing: Set<String>
    public init(_ values: [String: StoredValue] = [:], removing: Set<String> = []) {
        self.values = values
        self.removing = removing
    }
}
public protocol SettingsStorage: AnyObject {
    func load() throws -> [String: StoredValue]
    func apply(_ patch: SettingsPatch) throws
}
public protocol CalendarSettingsStorage: SettingsStorage {}
public protocol SoundSettingsStorage: SettingsStorage {}
public protocol AppearanceSettingsStorage: SettingsStorage {}
public protocol ProgressSettingsStorage: SettingsStorage {}
public enum DocumentFailure: Error { case foreignSetting(String), invalidEnvelope }
