import Foundation

enum ProgressAggregation {
    static func date(_ stamp: String?) -> Date? {
        guard let stamp else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
    }
    static func days(_ records: [ProgressRecord], _ activeMs: Double, kind: String,
                     now: Date, calendar: Calendar) -> [ProgressDay] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).map { offset in
            let day = calendar.date(byAdding: .day, value: offset - 6, to: today)!
            let end = calendar.date(byAdding: .day, value: 1, to: day)!
            var deep = 0.0, shallow = 0.0
            for record in records {
                guard let date = date(record.endedAt), date >= day, date < end,
                      record.elapsedMs.isFinite, record.elapsedMs > 0 else { continue }
                if record.kind == "shallow" { shallow += record.elapsedMs } else { deep += record.elapsedMs }
            }
            if offset == 6, activeMs.isFinite, activeMs > 0 {
                if kind == "shallow" { shallow += activeMs } else { deep += activeMs }
            }
            return ProgressDay(date: day, deepMs: deep, shallowMs: shallow)
        }
    }
    static func objectives(_ records: [ProgressRecord], period: String, now: Date,
                           calendar: Calendar) -> [ObjectiveProgress] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let count = period == "today" ? 1 : period == "month" ? 30 : 7
        let start = calendar.date(byAdding: .day, value: -count, to: end)!
        var groups: [String: (String, Double, Double)] = [:]
        for record in records {
            guard let date = date(record.endedAt), date >= start, date < end,
                  record.elapsedMs.isFinite, record.elapsedMs > 0 else { continue }
            let name = record.objective.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            let key = name.lowercased(with: Locale(identifier: "es"))
            var row = groups[key] ?? (name.isEmpty ? "Sin objetivo" : name, 0, 0)
            if record.kind == "shallow" { row.2 += record.elapsedMs } else { row.1 += record.elapsedMs }
            groups[key] = row
        }
        let total = groups.values.reduce(0) { $0 + $1.1 + $1.2 }
        return groups.values.map { ObjectiveProgress(name: $0.0, deepMs: $0.1, shallowMs: $0.2,
            percent: total > 0 ? ($0.1 + $0.2) / total * 100 : 0) }.sorted {
            $0.totalMs == $1.totalMs ? $0.name.compare($1.name, locale: Locale(identifier: "es")) == .orderedAscending : $0.totalMs > $1.totalMs
        }
    }
}
