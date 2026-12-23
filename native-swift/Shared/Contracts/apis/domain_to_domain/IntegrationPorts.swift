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
