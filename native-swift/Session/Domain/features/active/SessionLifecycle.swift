import Foundation

extension ActiveSessions {
    func start(objective: String) throws {
        guard active == nil else { throw SessionFailure.invalidTransition }
        try transaction { active = newRecord(configuration: configuration, objective: objective) }
    }
    func newRecord(configuration: SessionConfiguration, objective: String) -> SessionRecord {
        let now = clock.now
        let target = configuration.mode == "stopwatch" ? 43200000 : Double(configuration.minutes * 60000)
        let provisional = configuration.mode == "stopwatch" ? 300000 : target
        return SessionRecord(id: identify(), objective: String(objective.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180)),
            kind: configuration.kind, mode: configuration.mode, targetMs: target, elapsedMs: 0,
            checkpointAt: SessionTime.stamp(now), segments: [SessionSegment(start: SessionTime.stamp(now),
            end: nil, elapsedMs: 0, provisionalEnd: SessionTime.stamp(now + provisional))],
            since: now, startedAt: SessionTime.stamp(now), phase: "running", audioPaused: false)
    }
    func pause() throws {
        guard var record = active, record.phase == "running" else { throw SessionFailure.invalidTransition }
        SessionTime.pause(&record, at: clock.now)
        try transaction { active = record }
    }
    func resume() throws {
        guard var record = active, record.phase == "paused" else { throw SessionFailure.invalidTransition }
        if let deadline = record.deadline, clock.now >= deadline { try finish(); return }
        materializeLegacySegments(&record)
        SessionTime.resume(&record, at: clock.now)
        try transaction { active = record }
    }
    func finish() throws {
        guard var record = active else { throw SessionFailure.invalidTransition }
        let now = clock.now
        let overrun = record.phase == "running"
            ? max(0, record.elapsedMs + max(0, now - (record.since ?? now)) - record.targetMs) : 0
        SessionTime.pause(&record, at: now)
        record.phase = "finished"
        record.since = nil
        record.endedAt = record.endedAt ?? SessionTime.stamp(min(now - overrun, record.deadline ?? .greatestFiniteMagnitude))
        record.result = (record.reviewDraft ?? record.result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try transaction {
                if !saved.contains(where: { $0.id == record.id }) { saved.insert(record, at: 0) }
                active = nil
            }
        } catch {
            record.phase = "paused"
            record.endedAt = nil
            active = record
            throw error
        }
    }
}
