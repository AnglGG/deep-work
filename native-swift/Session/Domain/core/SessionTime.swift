import Foundation

enum SessionTime {
    // Making a formatter costs far more than using it, and a start alone writes five stamps. Never changed once made.
    private static let lock = NSLock()
    nonisolated(unsafe) private static let precise: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let whole = ISO8601DateFormatter()
    static func stamp(_ milliseconds: Double) -> String {
        lock.withLock { precise.string(from: Date(timeIntervalSince1970: milliseconds / 1000)) }
    }
    static func milliseconds(_ stamp: String?) -> Double? {
        guard let stamp else { return nil }
        return lock.withLock { precise.date(from: stamp) ?? whole.date(from: stamp) }.map { $0.timeIntervalSince1970 * 1000 }
    }
    static func elapsed(_ record: SessionRecord, at now: Double) -> Double {
        let delta = record.phase == "running" ? max(0, min(now, record.deadline ?? now) - (record.since ?? now)) : 0
        return min(record.targetMs, record.elapsedMs + delta)
    }
    static func checkpoint(_ record: inout SessionRecord, at now: Double) {
        let elapsed = elapsed(record, at: now)
        if let index = record.segments?.indices.last, record.segments?[index].end == nil {
            record.segments?[index].elapsedMs += elapsed - record.elapsedMs
        }
        record.elapsedMs = elapsed
        record.since = now
        record.checkpointAt = stamp(now)
    }
    static func pause(_ record: inout SessionRecord, at now: Double) {
        guard record.phase == "running" else { return }
        let since = record.since ?? now
        let previous = record.elapsedMs
        checkpoint(&record, at: now)
        if let index = record.segments?.indices.last, record.segments?[index].end == nil {
            record.segments?[index].end = stamp(since + record.elapsedMs - previous)
        }
        record.phase = "paused"
        record.since = nil
    }
    static func resume(_ record: inout SessionRecord, at now: Double) {
        let extensionMs = record.mode == "stopwatch" ? 300000 : record.targetMs - record.elapsedMs
        let end = stamp(min(now + extensionMs, record.deadline ?? .greatestFiniteMagnitude))
        if record.segmentBoundary != true, let index = record.segments?.indices.last,
           record.segments?[index].removed != true, let stopped = milliseconds(record.segments?[index].end), now >= stopped, now - stopped < 60000 {
            record.segments?[index].end = nil
            record.segments?[index].provisionalEnd = end
        } else {
            record.segments = (record.segments ?? []) + [SessionSegment(start: stamp(now), end: nil,
                                                                         elapsedMs: 0, provisionalEnd: end)]
        }
        record.segmentBoundary = false
        record.phase = "running"
        record.since = now
        record.checkpointAt = stamp(now)
    }
}
