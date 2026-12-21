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
        if let deadline = record.deadline, deadline < end { record.deadline = end }
        if record.phase == "running", let index = record.segments?.indices.last, record.segments?[index].end == nil {
            record.segments?[index].provisionalEnd = SessionTime.stamp(min(end, record.deadline ?? .greatestFiniteMagnitude))
        }
        try transaction { active = record }
    }

    /// Retargets the open timer to end at `endAtMs` (wall-clock ms) and/or updates its objective so resizing, moving
    /// or renaming a running calendar block updates the notch immediately.
    func retarget(endAtMs: Double?, objective: String?) throws {
        guard var record = active, ["running", "paused"].contains(record.phase) else {
            throw SessionFailure.invalidTransition
        }
        let now = clock.now
        var changed = false
        if let raw = objective {
            let trimmed = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
            if !trimmed.isEmpty, record.objective != trimmed { record.objective = trimmed; changed = true }
        }
        if let endAtMs, endAtMs.isFinite {
            let currentElapsed = record.elapsedMs + (record.phase == "running" ? max(0, min(now, record.deadline ?? now) - (record.since ?? now)) : 0)
            let remaining = endAtMs - now
            if remaining > 0 {
                let target = min(43_200_000, max(currentElapsed + 1000, currentElapsed + remaining))
                let differs = record.overtimeFromMs != nil || (record.mode == "timer" && abs(record.targetMs - target) >= 1500)
                if differs {
                    if record.phase == "running" { SessionTime.checkpoint(&record, at: now) }
                    if record.mode == "stopwatch", record.overtimeFromMs != nil {
                        record.mode = "timer"; record.overtimeFromMs = nil
                    }
                    if record.mode == "timer" {
                        record.targetMs = min(43_200_000, max(record.elapsedMs + 1000, record.elapsedMs + remaining))
                        let newEnd = now + record.targetMs - record.elapsedMs
                        if let deadline = record.deadline, deadline < newEnd { record.deadline = newEnd }
                        if record.phase == "running", let index = record.segments?.indices.last, record.segments?[index].end == nil {
                            record.segments?[index].provisionalEnd = SessionTime.stamp(min(newEnd, record.deadline ?? .greatestFiniteMagnitude))
                        }
                        changed = true
                    }
                }
            } else if record.mode == "timer" {
                if record.phase == "running" {
                    SessionTime.checkpoint(&record, at: now)
                    record.overtimeFromMs = max(60_000, record.elapsedMs)
                    record.mode = "stopwatch"
                    record.targetMs = 43_200_000
                    if let index = record.segments?.indices.last, record.segments?[index].end == nil {
                        record.segments?[index].provisionalEnd = SessionTime.stamp(now + 300_000)
                    }
                    changed = true
                } else if abs(record.targetMs - record.elapsedMs) >= 1500 {
                    record.targetMs = max(60_000, record.elapsedMs)
                    changed = true
                }
            }
        }
        guard changed else { return }
        try transaction { active = record }
    }
}
