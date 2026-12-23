import Foundation

/// Atomic storage receipt for record changes; Calendar policy stays outside persistence.
public struct SessionEffectReceipt: Codable, Equatable {
    public let id: String
    public let version: String
}
extension CompatibleDocument {
    public func pendingSessionEffects() throws -> [SessionEffectReceipt] {
        try read(SessionEffectJournal.read)
    }
    public func acknowledgeSessionEffect(_ receipt: SessionEffectReceipt) throws {
        try transaction { envelope in
            let pending = try SessionEffectJournal.read(envelope).filter { $0 != receipt }
            try SessionEffectJournal.write(pending, into: &envelope)
        }
    }
}
enum SessionEffectJournal {
    static let key = "sessionEffectJournal"
    static func read(_ value: [String: Any]) throws -> [SessionEffectReceipt] {
        guard let raw = value[key] else { return [] }
        // As this app writes them; anything else is for the decoder to read or refuse.
        if let list = raw as? [[String: String]], list.allSatisfy({ $0["id"] != nil && $0["version"] != nil }) {
            return list.map { SessionEffectReceipt(id: $0["id"]!, version: $0["version"]!) }
        }
        return try JSONDecoder().decode([SessionEffectReceipt].self, from: JSONSerialization.data(withJSONObject: raw))
    }
    static func write(_ value: [SessionEffectReceipt], into envelope: inout [String: Any]) throws {
        if value.isEmpty { envelope.removeValue(forKey: key) }
        else { envelope[key] = value.map { ["id": $0.id, "version": $0.version] } }
    }
    static func records(_ envelope: [String: Any]) -> [[String: Any]] {
        (envelope["sessions"] as? [[String: Any]] ?? []) + ((envelope["active"] as? [String: Any]).map { [$0] } ?? [])
    }
    static func signature(_ raw: [String: Any]) throws -> Data {
        var value = raw
        for key in CalendarSyncFields.keys { value.removeValue(forKey: key) }
        value.removeValue(forKey: "audioPaused")
        if let segments = value["segments"] as? [[String: Any]] {
            value["segments"] = segments.map { segment in segment.filter { !CalendarSyncFields.keys.contains($0.key) } }
        }
        return try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    }
    static func recordChanges(from before: [String: Any], into after: inout [String: Any]) throws {
        var old: [String: [String: Any]] = [:]
        for record in records(before) {
            if let id = record["id"] as? String, old[id] == nil { old[id] = record }
        }
        var pending = try read(after)
        for record in records(after) {
            guard let id = record["id"] as? String else { continue }
            if let previous = old[id] {
                if SessionJSON.same(previous, record) { continue }
                if try signature(previous) == signature(record) { continue }
            }
            pending.removeAll { $0.id == id }
            pending.append(SessionEffectReceipt(id: id, version: UUID().uuidString))
        }
        try write(pending, into: &after)
    }
}
