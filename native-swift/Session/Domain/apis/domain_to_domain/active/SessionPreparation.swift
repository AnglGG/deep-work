import Foundation

/// Calendar validates visibility, classification and freshness before returning this value.
public struct PreparedSession: Sendable {
    public let minutes: Int
    public let kind: String
    public let objective: String
    public let metadata: CalendarSyncFields
    public let deadline: Double?
    public init(minutes: Int, kind: String, objective: String, metadata: CalendarSyncFields, deadline: Double? = nil) {
        self.deadline = deadline
        self.minutes = minutes
        self.kind = kind
        self.objective = objective
        self.metadata = metadata
    }
}
public protocol SessionPreparedCommands: AnyObject {
    func startPrepared(_ plan: PreparedSession) throws
}
public protocol SessionLifecycleCommands: AnyObject {
    func suspend() throws
    func recoverReview() throws
    /// The app died with the session running: the last moment counted, in milliseconds. nil once it goes on, or ends.
    var cutShort: Double? { get }
}
public func sessionPreparation(for reading: any SessionsReading) -> (any SessionPreparedCommands)? {
    reading as? ActiveSessions
}
public func sessionLifecycle(for reading: any SessionsReading) -> (any SessionLifecycleCommands)? {
    reading as? ActiveSessions
}
