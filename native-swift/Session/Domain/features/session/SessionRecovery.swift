import Foundation

extension ActiveSessions {
    func recoverActive() {
        guard var record = active, record.phase == "running" else { return }
        // Legacy stopwatch has no checkpoint segments and intentionally retains its timestamp.
        guard record.segments != nil || record.mode != "stopwatch" else { return }
        if let index = record.segments?.indices.last, record.segments?[index].end == nil {
            record.segments?[index].end = record.checkpointAt ?? SessionTime.stamp(record.since ?? clock.now)
        }
        cut = SessionTime.milliseconds(record.checkpointAt).map { (record.id, $0) }
        record.phase = "paused"
        record.since = nil
        active = record
    }
    func stopwatchNeedsExtension() -> Bool {
        guard let record = active, record.mode == "stopwatch", record.phase == "running",
              let end = SessionTime.milliseconds(record.segments?.last?.provisionalEnd) else { return false }
        return clock.now >= end
    }
    func extendStopwatchSegment(_ record: inout SessionRecord) {
        guard record.mode == "stopwatch", let index = record.segments?.indices.last,
              let end = SessionTime.milliseconds(record.segments?[index].provisionalEnd), clock.now >= end else { return }
        record.segments?[index].provisionalEnd = SessionTime.stamp(clock.now + 300000)
    }
    func materializeLegacySegments(_ record: inout SessionRecord) {
        guard record.segments == nil else { return }
        let end = record.endedAt ?? SessionTime.stamp((SessionTime.milliseconds(record.startedAt) ?? clock.now) + record.elapsedMs)
        record.segments = [SessionSegment(compatibilityPayload: Data("{\"legacyMarker\":true}".utf8),
                                         start: record.startedAt, end: end, elapsedMs: record.elapsedMs,
                                         calendarSync: record.calendarSync)]
    }
}
