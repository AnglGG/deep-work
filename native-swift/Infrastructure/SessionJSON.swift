import Foundation

enum SessionJSON {
    static func decode(_ original: [String: Any]) throws -> SessionRecord {
        var data = original
        data["calendarSync"] = ["values": original.filter { CalendarSyncFields.keys.contains($0.key) }]
        data["objective"] = data["objective"] ?? ""
        data["kind"] = data["kind"] ?? "deep"
        data["mode"] = data["mode"] ?? "timer"
        data["audioPaused"] = data["audioPaused"] ?? false
        data["phase"] = data["phase"] ?? "finished"
        data["targetMs"] = data["targetMs"] ?? data["elapsedMs"] ?? 0
        data["startedAt"] = data["startedAt"] ?? data["endedAt"] ?? "1970-01-01T00:00:00.000Z"
        if let segments = data["segments"] as? [[String: Any]] {
            data["segments"] = segments.map { segment -> [String: Any] in
                var copy = segment
                copy["calendarSync"] = ["values": segment.filter { CalendarSyncFields.keys.contains($0.key) }]
                copy["elapsedMs"] = copy["elapsedMs"] ?? 0
                return copy
            }
        }
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: data))
    }
    static func flattenCalendar(_ value: inout [String: Any]) {
        if let metadata = value.removeValue(forKey: "calendarSync") as? [String: Any],
           let values = metadata["values"] as? [String: Any] {
            value.merge(values) { _, new in new }
        }
    }
    static func encode(_ record: SessionRecord, previous: [String: Any]) throws -> [String: Any] {
        var encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as! [String: Any]
        flattenCalendar(&encoded)
        var merged = previous.filter { !CalendarSyncFields.keys.contains($0.key) }.merging(encoded) { _, value in value }
        for key in ["since", "endedAt", "checkpointAt", "segments", "result"] where encoded[key] == nil {
            merged[key] = key == "since" ? NSNull() : nil
        }
        if let segments = encoded["segments"] as? [[String: Any]] {
            let old = previous["segments"] as? [[String: Any]] ?? []
            merged["segments"] = segments.enumerated().map { index, segment in
                var segment = segment
                flattenCalendar(&segment)
                var value = (index < old.count ? old[index] : [:]).filter { !CalendarSyncFields.keys.contains($0.key) }.merging(segment) { _, new in new }
                if segment["end"] == nil { value["end"] = NSNull() }
                return value
            }
        }
        return merged
    }
}
