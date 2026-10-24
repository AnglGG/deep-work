import Foundation

// Values and intents only. Framework handles and mutable domain state stay private.
public struct CalendarSessionIntent: Sendable {
    public let sessionID: String
    public let segmentIndex: Int
    public let objective: String
    public let start: String
    public let end: String?
    public let elapsedMs: Double
    public init(sessionID: String, segmentIndex: Int, objective: String,
                start: String, end: String?, elapsedMs: Double) {
        self.sessionID = sessionID
        self.segmentIndex = segmentIndex
        self.objective = objective
        self.start = start
        self.end = end
        self.elapsedMs = elapsedMs
    }
}
public protocol CalendarSessionSync {
    func reconcile(_ intents: [CalendarSessionIntent]) throws
}
public enum SessionSoundIntent: Sendable { case prepare, play, pause, finish }
public protocol SessionSoundOutput { func handle(_ intent: SessionSoundIntent) throws }
public struct ShellSessionStatus: Sendable {
    public let phase: String
    public let clock: String
    public let objective: String
    public init(phase: String, clock: String, objective: String) {
        self.phase = phase
        self.clock = clock
        self.objective = objective
    }
}
public protocol ShellSessionOutput { func update(_ status: ShellSessionStatus) }
