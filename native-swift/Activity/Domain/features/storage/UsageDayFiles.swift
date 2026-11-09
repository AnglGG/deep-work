import Foundation

/// One JSON array of intervals per local day (`yyyy-MM-dd.json`), written atomically.
struct UsageDayFiles {
    let directory: URL
    let calendar: Calendar
    static let mergeGap: TimeInterval = 1

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()

    /// Splits at local midnight; merges with the day's last interval of the same app when contiguous.
    func append(_ interval: UsageInterval) throws {
        var start = interval.start
        while start < interval.end {
            let day = calendar.startOfDay(for: start)
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            var piece = interval
            piece.start = start
            piece.end = min(interval.end, next)
            var stored = try load(day)
            if let last = stored.last, last.device == piece.device, last.bundleID == piece.bundleID,
               last.start <= piece.start, last.end.addingTimeInterval(Self.mergeGap) >= piece.start {
                stored[stored.count - 1].end = max(last.end, piece.end)
                stored[stored.count - 1].appName = piece.appName ?? last.appName
            } else {
                stored.append(piece)
            }
            try write(stored, day)
            start = piece.end
        }
    }

    func intervals(from start: Date, to end: Date) throws -> [UsageInterval] {
        var result: [UsageInterval] = []
        var day = calendar.startOfDay(for: start)
        while day < end {
            result += try load(day)
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return result
    }

    /// Removes day files older than `days` days before `now`.
    func prune(now: Date, keepingDays days: Int) throws {
        let limit = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))!
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            if let day = date(fromName: name), day < limit {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }

    func load(_ day: Date) throws -> [UsageInterval] {
        let url = file(day)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try Self.decoder.decode([UsageInterval].self, from: Data(contentsOf: url))
    }

    private func write(_ intervals: [UsageInterval], _ day: Date) throws {
        try Self.encoder.encode(intervals).write(to: file(day), options: .atomic)
    }

    func file(_ day: Date) -> URL {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let name = String(format: "%04d-%02d-%02d.json", parts.year!, parts.month!, parts.day!)
        return directory.appendingPathComponent(name)
    }

    private func date(fromName name: String) -> Date? {
        let parts = name.split(separator: ".")
        guard parts.count == 2, parts[1] == "json" else { return nil }
        let numbers = parts[0].split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data { try encoder.encode(value) }
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder.decode(type, from: data)
    }
}
