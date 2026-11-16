import Foundation

/// Past its target a timer keeps counting, so what a task really took is measured. It stops when Ángel stops it,
/// at its deadline (the next event), or after `overtimeIdleMs` without input on the Mac, that idle time left out.
extension ActiveSessions {
    static let overtimeIdleMs = 300_000.0

    var idleMs: Double { (clock as? SessionIdleClock)?.idleMs ?? 0 }
    /// A gap this long since the last tick means the app was not ticking (the Mac slept): nobody was working.
    static let overtimeGapMs = 60_000.0

    /// How long nobody has been at an overtime that must stop: 5 idle minutes, or the gap since the last tick.
    func overtimeAway(_ record: SessionRecord) -> Double? {
        // Never before the running part began: a pause in between is not time away.
        let last = max(lastTickAt ?? SessionTime.milliseconds(record.checkpointAt) ?? clock.now, record.since ?? -.infinity)
        let gap = clock.now - last
        if gap >= Self.overtimeGapMs { return gap }
        let idle = idleMs
        return idle >= Self.overtimeIdleMs ? idle : nil
    }

    func startOvertime() throws {
        guard var record = active, record.mode == "timer", record.phase == "running" else { return }
        SessionTime.checkpoint(&record, at: clock.now)
        record.overtimeFromMs = record.targetMs
        record.mode = "stopwatch"
        record.targetMs = 43200000
        if let index = record.segments?.indices.last, record.segments?[index].end == nil {
            record.segments?[index].provisionalEnd = SessionTime.stamp(clock.now + 300000)
        }
        try transaction { active = record }
    }

    /// Ends an overtime nobody is at: the session closes `away` ago, never before its target.
    func finishIdle(away: Double) throws {
        guard var record = active, record.phase == "running", let from = record.overtimeFromMs else { return }
        let now = clock.now, cut = now - away
        // Since the last checkpoint, pause right where nobody was there any more; before it (idle while ticking),
        // pause now and take the idle part back out.
        if let since = record.since, cut >= since { SessionTime.pause(&record, at: cut); record.endedAt = SessionTime.stamp(cut); active = record; try finish(); return }
        SessionTime.pause(&record, at: now)
        var trim = max(0, min(away, record.elapsedMs - from))
        if let index = record.segments?.indices.last {
            trim = min(trim, record.segments?[index].elapsedMs ?? 0)
            record.segments?[index].elapsedMs -= trim
            record.segments?[index].end = SessionTime.stamp(now - trim)
        }
        record.elapsedMs -= trim
        record.endedAt = SessionTime.stamp(now - trim)
        active = record
        try finish()
    }
}
