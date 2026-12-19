import Foundation

/// «+15 min» on the block in progress: its timer gets `minutes` more. Past its target (an overtime counting as a
/// stopwatch) it becomes a timer again with `minutes` left from now. A hard deadline (the next event) moves only as far
/// as the new end needs.
extension ActiveSessions {
    func addTime(minutes: Int) throws {
        guard var record = active, (1...240).contains(minutes), ["running", "paused"].contains(record.phase) else {
            throw SessionFailure.invalidTransition
        }
        let now = clock.now, extra = Double(minutes * 60000)
        if record.phase == "running" { SessionTime.checkpoint(&record, at: now) }
        if record.mode == "stopwatch", record.overtimeFromMs != nil {
            record.mode = "timer"; record.overtimeFromMs = nil
            record.targetMs = record.elapsedMs + extra
        } else {
            guard record.mode == "timer" else { throw SessionFailure.invalidTransition }
            record.targetMs += extra
        }
        let end = now + record.targetMs - record.elapsedMs
        if let deadline = record.deadline, record.phase == "running", deadline < end { record.deadline = end }
        if record.phase == "running", let index = record.segments?.indices.last, record.segments?[index].end == nil {
            record.segments?[index].provisionalEnd = SessionTime.stamp(min(end, record.deadline ?? .greatestFiniteMagnitude))
        }
        try transaction { active = record }
    }
}
