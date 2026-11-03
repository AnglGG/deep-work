import Foundation

enum SessionJSON {
    static let recordKeys: Set<String> = ["deepWorkRegistrationSource", "id", "objective", "kind", "mode", "targetMs", "elapsedMs",
        "checkpointAt", "segments", "since", "startedAt", "phase", "audioPaused", "endedAt", "result",
        "quality", "interruptions", "segmentBoundary", "reviewDraft", "deadline"]
    static let segmentKeys: Set<String> = ["start", "end", "elapsedMs", "provisionalEnd", "removed"]
    static func prepare(_ original: [String: Any], keys: Set<String>) throws -> [String: Any] {
        var data = original
        let extras = original.filter { !keys.contains($0.key) && !CalendarSyncFields.keys.contains($0.key) }
        data["compatibilityPayload"] = try JSONSerialization.data(withJSONObject: extras, options: [.sortedKeys]).base64EncodedString()
        data["calendarSync"] = ["values": original.filter { CalendarSyncFields.keys.contains($0.key) }]
        return data
    }
    static func decode(_ original: [String: Any]) throws -> SessionRecord {
        var data = try prepare(original, keys: recordKeys)
        data["objective"] = data["objective"] ?? ""
        data["kind"] = data["kind"] ?? "deep"
        data["mode"] = data["mode"] ?? "timer"
        data["audioPaused"] = data["audioPaused"] ?? false
        data["phase"] = data["phase"] ?? "finished"
        data["targetMs"] = data["targetMs"] ?? data["elapsedMs"] ?? 0
        data["startedAt"] = data["startedAt"] ?? data["endedAt"] ?? "1970-01-01T00:00:00.000Z"
        if let segments = data["segments"] as? [[String: Any]] {
            data["segments"] = try segments.map { segment in
                var copy = try prepare(segment, keys: segmentKeys)
                copy["elapsedMs"] = copy["elapsedMs"] ?? 0
                return copy
            }
        }
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: data))
    }
    static func flatten(_ encoded: [String: Any], previous: [String: Any],
                        keys: Set<String>) throws -> [String: Any] {
        var known = encoded
        let payload = known.removeValue(forKey: "compatibilityPayload") as? String
        let extras = try payload.flatMap { Data(base64Encoded: $0) }.map {
            try JSONSerialization.jsonObject(with: $0) as? [String: Any] ?? [:]
        } ?? [:]
        var value = previous.filter { !keys.contains($0.key) && !CalendarSyncFields.keys.contains($0.key) }
        value.merge(extras.filter { !keys.contains($0.key) && !CalendarSyncFields.keys.contains($0.key) }) { _, new in new }
        if let metadata = known.removeValue(forKey: "calendarSync") as? [String: Any],
           let fields = metadata["values"] as? [String: Any] {
            value.merge(fields) { _, new in new }
        }
        value.merge(known) { _, new in new }
        return value
    }
    static func encode(_ record: SessionRecord, previous: [String: Any]) throws -> [String: Any] {
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as! [String: Any]
        var merged = try flatten(encoded, previous: previous, keys: recordKeys)
        if encoded["since"] == nil { merged["since"] = NSNull() }
        if let segments = encoded["segments"] as? [[String: Any]] {
            let old = previous["segments"] as? [[String: Any]] ?? []
            merged["segments"] = try segments.map { segment in
                var value = try flatten(segment, previous: old.first {
                    ($0["start"] as? String) == (segment["start"] as? String)
                } ?? [:], keys: segmentKeys)
                if segment["end"] == nil { value["end"] = NSNull() }
                return value
            }
        }
        return merged
    }
}
