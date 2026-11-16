import Foundation

public struct SessionConfiguration: Equatable, Sendable {
    public let minutes: Int
    public let mode: String
    public let kind: String
    public init(minutes: Int = 45, mode: String = "timer", kind: String = "deep") {
        self.minutes = minutes
        self.mode = mode
        self.kind = kind
    }
}

public struct SessionsArchive: Sendable {
    public let configuration: SessionConfiguration
    public let active: SessionRecord?
    public let records: [SessionRecord]
    public init(configuration: SessionConfiguration, active: SessionRecord?, records: [SessionRecord]) {
        self.configuration = configuration
        self.active = active
        self.records = records
    }
}

public protocol SessionClock { var now: Double { get } }
/// A clock that also knows how long the Mac has gone without input: a timer past its target stops after `overtimeIdleMs`.
public protocol SessionIdleClock: SessionClock { var idleMs: Double { get } }
public protocol SessionStorage {
    func load() throws -> SessionsArchive
    func save(_ archive: SessionsArchive) throws
}
/// A scoped settings write must preserve records and pending effects from other writers.
public protocol SessionConfigurationStorage: SessionStorage {
    func saveConfiguration(_ configuration: SessionConfiguration) throws
}
public protocol SessionsReading: AnyObject {
    func snapshot() -> SessionSnapshot
    /// Changes whenever closed records are assigned or mutated; nil readers are never cached.
    var recordsRevision: UUID? { get }
    func records() -> [SessionRecord]
}
public protocol SessionCommands: AnyObject {
    func configure(_ configuration: SessionConfiguration) throws
    func start(objective: String) throws
    func pause() throws
    func resume() throws
    func finish() throws
    func checkpoint() throws
    func tick() throws
}
public protocol SessionAudioControl: AnyObject { func setAudioPaused(_ paused: Bool) throws }
public protocol SessionsAPI: SessionsReading, SessionCommands, SessionAudioControl, SessionCalendarMetadata, SessionCompletionCommands {}
public struct SessionSnapshot: Sendable {
    public let configuration: SessionConfiguration
    public let active: SessionRecord?
    public let elapsedMs: Double
    public let remainingMs: Double
}
public enum SessionFailure: Error { case invalidConfiguration, invalidTransition }

public func makeSessions(storage: SessionStorage, clock: SessionClock,
                         identify: @escaping () -> String = { UUID().uuidString }) throws -> any SessionsAPI {
    try ActiveSessions(storage: storage, clock: clock, identify: identify)
}

public extension SessionsReading { var recordsRevision: UUID? { nil } }
