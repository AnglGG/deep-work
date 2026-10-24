import Foundation

enum ProgressExport {
    static func data(records: [ProgressRecord], now: Date) throws -> Data {
        let encoded = try JSONEncoder().encode(records)
        let raw = try JSONSerialization.jsonObject(with: encoded) as! [[String: Any]]
        func flatten(_ item: [String: Any]) -> [String: Any] {
            var result = item
            if let sync = result.removeValue(forKey: "calendarSync") as? [String: Any],
               let values = sync["values"] as? [String: Any] { result.merge(values) { _, new in new } }
            if let segments = result["segments"] as? [[String: Any]] { result["segments"] = segments.map(flatten) }
            return result
        }
        return try JSONSerialization.data(withJSONObject: ["version": 1,
            "exportedAt": ISO8601DateFormatter().string(from: now), "sessions": raw.map(flatten)],
            options: [.prettyPrinted, .sortedKeys])
    }
}
