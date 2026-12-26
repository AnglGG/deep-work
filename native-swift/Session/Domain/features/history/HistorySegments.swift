import Foundation

extension HistoryCommands {
    func segmentRecord(_ id: String, _ segment: Int, _ expected: SessionRecord) throws -> (Int, SessionRecord) {
        let index = owner.active?.id == id ? -1 : try position(id)
        let record = index == -1 ? owner.active! : owner.saved[index]
        guard HistoryComparison.same(record, expected) else { throw HistoryFailure.conflict }
        guard let segments = record.segments, segments.indices.contains(segment),
              segments[segment].end != nil, segments[segment].removed != true else { throw HistoryFailure.unavailable }
        return (index, record)
    }
    func editSegment(id: String, index: Int, expected: SessionRecord,
                     start: String, end: String, objective: String) throws -> HistoryReceipt {
        var (position, record) = try segmentRecord(id, index, expected)
        guard let startMs = SessionTime.milliseconds(start), let endMs = SessionTime.milliseconds(end),
              endMs > startMs, !objective.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HistoryFailure.invalidFields }
        for (otherIndex, other) in (record.segments ?? []).enumerated() where otherIndex != index && other.removed != true {
            if let a = SessionTime.milliseconds(other.start), let b = SessionTime.milliseconds(other.end ?? other.provisionalEnd),
               a < endMs && b > startMs { throw HistoryFailure.invalidFields }
        }
        let previous = record.segments![index].elapsedMs
        record.segments?[index].start = SessionTime.stamp(startMs)
        record.segments?[index].end = SessionTime.stamp(endMs)
        record.segments?[index].elapsedMs = min(previous, endMs - startMs)
        record.elapsedMs += record.segments![index].elapsedMs - previous
        record.objective = String(objective.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        HistoryComparison.updateBounds(&record)
        return try commit(index: position, after: record, segment: index, operation: .editSegment)
    }
    func deleteSegment(id: String, index: Int, expected: SessionRecord) throws -> HistoryReceipt {
        var (position, record) = try segmentRecord(id, index, expected)
        record.elapsedMs = max(0, record.elapsedMs - record.segments![index].elapsedMs)
        record.segments?[index].removed = true
        HistoryComparison.updateBounds(&record)
        return try commit(index: position, after: record, segment: index, operation: .deleteSegment)
    }
}
enum HistoryComparison {
    static func same(_ left: SessionRecord, _ right: SessionRecord) -> Bool {
        func content(_ value: SessionRecord) -> SessionRecord {
            var copy = value; copy.calendarSync = nil
            for index in copy.segments?.indices ?? 0..<0 { copy.segments?[index].calendarSync = nil }
            return copy
        }
        return content(left) == content(right)
    }
    static func updateBounds(_ record: inout SessionRecord) {
        let retained = (record.segments ?? []).filter { $0.removed != true }
        if let first = retained.map(\.start).min() { record.startedAt = first }
        if record.endedAt != nil, let last = retained.compactMap(\.end).max() { record.endedAt = last }
    }
}

extension HistoryCommands {
    /// A deliberate time correction credits added minutes too. The open stretch
    /// keeps counting from the checkpoint, never from its projected end.
    func correctTime(expected: SessionRecord, index: Int, start: Date, end: Date?) throws -> HistoryReceipt {
        let position = owner.active?.id == expected.id ? -1 : try position(expected.id)
        var record = position == -1 ? owner.active! : owner.saved[position]
        guard HistoryComparison.same(record, expected), let parts = record.segments,
              parts.indices.contains(index), parts[index].removed != true else { throw HistoryFailure.conflict }
        let now = owner.clock.now, a = (start.timeIntervalSince1970 * 1000).rounded()
        let b = end.map { ($0.timeIntervalSince1970 * 1000).rounded() } ?? now
        let live = parts[index].end == nil
        guard live == (end == nil), !live || record.phase == "running",
              a < b, b <= now, b - a <= 86400000 else { throw HistoryFailure.invalidFields }
        for (i, part) in parts.enumerated() where i != index && part.removed != true {
            guard i < index ? (SessionTime.milliseconds(part.end) ?? .infinity) <= a
                            : (SessionTime.milliseconds(part.start) ?? -.infinity) >= b else { throw HistoryFailure.invalidFields }
        }
        try validateManualOverlap(start: a, end: b, excluding: record.id)
        if record.phase == "running" { SessionTime.checkpoint(&record, at: now) }
        let delta = b - a - record.segments![index].elapsedMs
        record.elapsedMs = max(0, record.elapsedMs + delta)
        record.segments?[index].start = SessionTime.stamp(a)
        record.segments?[index].end = live ? nil : SessionTime.stamp(b)
        record.segments?[index].elapsedMs = b - a
        if position == -1 { record.targetMs = max(record.targetMs, record.elapsedMs) }
        if record.source == "manual" { record.targetMs = record.elapsedMs }
        if record.phase == "running", let last = parts.indices.last, parts[last].end == nil {
            let remaining = record.mode == "stopwatch" ? 300000 : max(0, record.targetMs - record.elapsedMs)
            record.segments?[last].provisionalEnd = SessionTime.stamp(min((record.since ?? now) + remaining, record.deadline ?? .infinity))
        }
        HistoryComparison.updateBounds(&record)
        return try commit(index: position, after: record, segment: index, operation: .editSegment)
    }
}
