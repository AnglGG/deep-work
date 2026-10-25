import Foundation

enum ProgressExport {
    static func data(records: [ProgressRecord], exporter: any ProgressRecordExporting, now: Date) throws -> Data {
        let raw = try JSONSerialization.jsonObject(with: exporter.exportSessionRecords(records))
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return try JSONSerialization.data(withJSONObject: ["version": 1,
            "exportedAt": formatter.string(from: now), "sessions": raw], options: [.prettyPrinted, .sortedKeys])
    }
}
