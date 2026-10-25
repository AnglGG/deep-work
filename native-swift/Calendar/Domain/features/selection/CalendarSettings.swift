import Foundation

public struct CalendarSettings: Sendable {
    public internal(set) var enabled = false, destination = ""
    public internal(set) var visibleIDs: [String] = []
    public internal(set) var overrides: [String: String] = [:]
    public internal(set) var plans: [String: StoredValue] = [:]
    init(_ values: [String: StoredValue]) {
        enabled = values["calendarEnabled"] == .bool(true)
        destination = values["calendarID"]?.string ?? ""
        if case .array(let ids) = values["calendarVisibleIDs"] { visibleIDs = ids.compactMap(\.string) }
        else { visibleIDs = destination.isEmpty ? [] : [destination] }
        visibleIDs = Array(Set(visibleIDs)).sorted()
        if case .object(let map) = values["calendarOverrides"] { overrides = map.compactMapValues(\.string) }
        if case .object(let map) = values["calendarPlans"] { plans = map }
    }
}
extension StoredValue {
    var string: String? { if case .string(let text) = self { return text }; return nil }
    var object: [String: StoredValue] { if case .object(let map) = self { return map }; return [:] }
}
func stored<T: Encodable>(_ value: T) throws -> StoredValue {
    try JSONDecoder().decode(StoredValue.self, from: JSONEncoder().encode(value))
}
func decoded<T: Decodable>(_ value: StoredValue, as type: T.Type) throws -> T {
    try JSONDecoder().decode(type, from: JSONEncoder().encode(value))
}
