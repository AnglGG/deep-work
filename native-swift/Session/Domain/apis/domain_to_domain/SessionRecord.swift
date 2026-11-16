import Foundation

public struct SessionSegment: Codable, Equatable, Sendable {
    // UTF-8 JSON object of legacy extras; nil means empty. Data is a value, never shared mutable JSON.
    public internal(set) var compatibilityPayload: Data? = nil
    public internal(set) var start: String
    public internal(set) var end: String?
    public internal(set) var elapsedMs: Double
    public internal(set) var provisionalEnd: String?
    public internal(set) var removed: Bool?
    public internal(set) var calendarSync: CalendarSyncFields?
}

public struct SessionRecord: Codable, Equatable, Sendable {
    public internal(set) var deadline: Double? = nil
    public internal(set) var source: String? = nil
    private enum CodingKeys: String, CodingKey {
        case source = "deepWorkRegistrationSource"
        case compatibilityPayload, id, objective, kind, mode, targetMs, elapsedMs, checkpointAt, segments
        case since, startedAt, phase, audioPaused, endedAt, reviewDraft, result, quality, interruptions
        case segmentBoundary, calendarSync, deadline, overtimeFromMs
    }
    /// A timer that ran past its target keeps counting: this is the target it had (it then runs as a stopwatch).
    public internal(set) var overtimeFromMs: Double? = nil
    // UTF-8 JSON object of legacy extras; nil means empty. Data is a value, never shared mutable JSON.
    public internal(set) var compatibilityPayload: Data? = nil
    public internal(set) var id: String
    public internal(set) var objective: String
    public internal(set) var kind: String
    public internal(set) var mode: String
    public internal(set) var targetMs: Double
    public internal(set) var elapsedMs: Double
    public internal(set) var checkpointAt: String?
    public internal(set) var segments: [SessionSegment]?
    public internal(set) var since: Double?
    public internal(set) var startedAt: String
    public internal(set) var phase: String
    public internal(set) var audioPaused: Bool
    public internal(set) var endedAt: String?
    public internal(set) var reviewDraft: String? = nil
    public internal(set) var result: String?
    public internal(set) var quality: Int?
    public internal(set) var interruptions: Int?
    public internal(set) var segmentBoundary: Bool?
    public internal(set) var calendarSync: CalendarSyncFields?
}
