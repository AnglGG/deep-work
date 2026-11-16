import Foundation

final class ActiveSessions: SessionsAPI {
    let storage: SessionStorage
    let clock: SessionClock
    let identify: () -> String
    var configuration: SessionConfiguration
    var active: SessionRecord?
    /// When the app last ticked (not persisted): a long gap in overtime means the Mac slept.
    var lastTickAt: Double?
    private(set) var recordsRevision: UUID? = UUID()
    var saved: [SessionRecord] { didSet { recordsRevision = UUID() } }

    init(storage: SessionStorage, clock: SessionClock, identify: @escaping () -> String) throws {
        self.storage = storage
        self.clock = clock
        self.identify = identify
        let archive = try storage.load()
        configuration = archive.configuration
        active = archive.active
        saved = archive.records
        recoverActive()
    }
    func snapshot() -> SessionSnapshot {
        let elapsed = active.map { SessionTime.elapsed($0, at: clock.now) } ?? 0
        return SessionSnapshot(configuration: configuration, active: active, elapsedMs: elapsed,
                               remainingMs: max(0, min((active?.targetMs ?? Double(configuration.minutes * 60000)) - elapsed,
                                   active?.deadline.map { $0 - clock.now } ?? .greatestFiniteMagnitude)))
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
        if let scoped = storage as? any SessionConfigurationStorage {
            try scoped.saveConfiguration(value)
            configuration = value
        } else { try transaction { configuration = value } }
    }
    func setAudioPaused(_ paused: Bool) throws {
        guard active != nil else { throw SessionFailure.invalidTransition }
        try transaction { active?.audioPaused = paused }
    }
    func checkpoint() throws {
        try transaction {
            if var record = active, record.phase == "running" {
                SessionTime.checkpoint(&record, at: clock.now)
                extendStopwatchSegment(&record)
                active = record
            }
        }
    }
    func tick() throws {
        guard let record = active else { return }
        if let deadline = record.deadline, clock.now >= deadline { try finish(); return }
        guard record.phase == "running" else { lastTickAt = nil; return }
        defer { lastTickAt = clock.now }
        if record.overtimeFromMs != nil, let away = overtimeAway(record) { try finishIdle(away: away) }
        else if snapshot().remainingMs == 0 {
            // A timer that reaches its target keeps counting (overtime); a deadline still ends it.
            if record.mode == "timer" { try startOvertime() } else { try finish() }
        }
        else if stopwatchNeedsExtension() { try checkpoint() }
        else if clock.now - (SessionTime.milliseconds(record.checkpointAt) ?? 0) > 15000 { try checkpoint() }
    }
}
