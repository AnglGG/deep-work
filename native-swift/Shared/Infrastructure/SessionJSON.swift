import Foundation

enum SessionJSON {
    static let recordKeys: Set<String> = ["deepWorkRegistrationSource", "id", "objective", "kind", "mode", "targetMs", "elapsedMs",
        "checkpointAt", "segments", "since", "startedAt", "phase", "audioPaused", "endedAt", "result",
        "quality", "interruptions", "segmentBoundary", "reviewDraft", "deadline", "overtimeFromMs"]
    static let segmentKeys: Set<String> = ["start", "end", "elapsedMs", "provisionalEnd", "removed"]
    static func prepare(_ original: [String: Any], keys: Set<String>) throws -> [String: Any] {
        var data = original
        let extras = original.filter { !keys.contains($0.key) && !CalendarSyncFields.keys.contains($0.key) }
        data["compatibilityPayload"] = try JSONSerialization.data(withJSONObject: extras, options: [.sortedKeys]).base64EncodedString()
        data["calendarSync"] = ["values": original.filter { CalendarSyncFields.keys.contains($0.key) }]
        return data
    }
    /// Every save compares each stored session with its record, and every load decodes them all: a stored session
    /// that has not changed since it was last decoded gives the same record without decoding it again.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var decoded: [String: (original: [String: Any], record: SessionRecord)] = [:]
    private static let limit = 4096
    static func decode(_ original: [String: Any]) throws -> SessionRecord {
        guard let id = original["id"] as? String else { return try decodeRecord(original) }
        lock.lock(); defer { lock.unlock() }
        if let known = decoded[id] {
            if shared(known.original, original) { return known.record }
            // Equal but another copy: that one is kept, so the next time there is nothing to walk.
            if same(known.original, original) { decoded[id]!.original = original; return known.record }
        }
        let record = try decodeRecord(original)
        if decoded.count >= limit { decoded.removeAll(keepingCapacity: true) }
        decoded[id] = (original, record)
        return record
    }
    /// The same stored session. One left untouched since the last save is the same dictionary holding the same
    /// objects, which needs no walk; anything else is compared value by value.
    static func same(_ first: [String: Any], _ second: [String: Any]) -> Bool {
        if shared(first, second) { return true }
        guard first.count == second.count else { return false }
        if zip(first, second).allSatisfy({ $0.key == $1.key && identical($0.value, $1.value) }) { return true }
        return first.allSatisfy { key, value in second[key].map { identical(value, $0) || same(value, $0) } ?? false }
    }
    /// Two copies of one dictionary that nobody has written to: Swift copies the storage on the first write, so the same
    /// storage is the same content. A save has 129 of these and walking them was a quarter of the time of a gesture.
    private static func shared<Value>(_ first: Value, _ second: Value) -> Bool {
        withUnsafeBytes(of: first) { first in withUnsafeBytes(of: second) { first.elementsEqual($0) } }
    }
    /// The same object of the document, known without reading it: one object of JSON (they never change once read), or one
    /// Swift dictionary or array with its storage unwritten. False says nothing: two equal copies are not the same object.
    static func untouched(_ first: Any, _ second: Any) -> Bool {
        if type(of: first) is AnyClass { return type(of: second) is AnyClass && identical(first, second) }
        if type(of: first) == [String: Any].self, type(of: second) == [String: Any].self { return shared(first as! [String: Any], second as! [String: Any]) }
        if type(of: first) == [Any].self, type(of: second) == [Any].self { return shared(first as! [Any], second as! [Any]) }
        return false
    }
    private static func identical(_ first: Any, _ second: Any) -> Bool { (first as AnyObject) === (second as AnyObject) }
    /// The same JSON value, type by type: `true` and `1` are different (one decodes, the other is rejected).
    static func same(_ first: Any, _ second: Any) -> Bool {
        switch (first, second) {
        case let (first as [String: Any], second as [String: Any]):
            return same(first, second)
        case let (first as [Any], second as [Any]):
            return first.count == second.count && zip(first, second).allSatisfy { identical($0, $1) || same($0, $1) }
        case let (first as NSNumber, second as NSNumber):
            return (CFGetTypeID(first) == CFBooleanGetTypeID()) == (CFGetTypeID(second) == CFBooleanGetTypeID()) && first == second
        case let (first as NSObject, second as NSObject):
            return first.isEqual(second)
        default: return false
        }
    }
    private static func decodeRecord(_ original: [String: Any]) throws -> SessionRecord {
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
