import Foundation

final class ActiveSessions: SessionsAPI {
    let storage: SessionStorage
    let clock: SessionClock
    let identify: () -> String
    var configuration: SessionConfiguration
    var active: SessionRecord?
    var saved: [SessionRecord]

    init(storage: SessionStorage, clock: SessionClock, identify: @escaping () -> String) throws {
        self.storage = storage
        self.clock = clock
        self.identify = identify
        let archive = try storage.load()
        configuration = archive.configuration
        active = archive.active
        saved = archive.records
        if var record = active, record.phase == "running" {
            if let index = record.segments?.indices.last, record.segments?[index].end == nil {
                record.segments?[index].end = record.checkpointAt ?? SessionTime.stamp(record.since ?? clock.now)
            }
            record.phase = "paused"
            record.since = nil
            active = record
        }
    }
    func snapshot() -> SessionSnapshot {
        let elapsed = active.map { SessionTime.elapsed($0, at: clock.now) } ?? 0
        return SessionSnapshot(configuration: configuration, active: active, elapsedMs: elapsed,
                               remainingMs: max(0, (active?.targetMs ?? Double(configuration.minutes * 60000)) - elapsed))
    }
    func records() -> [SessionRecord] { saved }
    func archive() -> SessionsArchive {
        SessionsArchive(configuration: configuration, active: active, records: saved)
    }
    func transaction(_ change: () throws -> Void) throws {
        let previous = archive()
        do {
            try change()
            try storage.save(archive())
        } catch {
            configuration = previous.configuration
            active = previous.active
            saved = previous.records
            throw error
        }
    }
    func configure(_ value: SessionConfiguration) throws {
        guard active == nil, (1...1440).contains(value.minutes),
              ["timer", "stopwatch"].contains(value.mode), ["deep", "shallow"].contains(value.kind)
        else { throw SessionFailure.invalidConfiguration }
        try transaction { configuration = value }
    }
    func setAudioPaused(_ paused: Bool) throws {
        guard active != nil else { throw SessionFailure.invalidTransition }
        try transaction { active?.audioPaused = paused }
    }
    func checkpoint() throws {
        try transaction {
            if var record = active, record.phase == "running" {
                SessionTime.checkpoint(&record, at: clock.now)
                active = record
            }
        }
    }
    func tick() throws {
        guard let record = active, record.phase == "running" else { return }
        if snapshot().remainingMs == 0 { try finish() }
        else if clock.now - (SessionTime.milliseconds(record.checkpointAt) ?? 0) > 15000 { try checkpoint() }
    }
}
