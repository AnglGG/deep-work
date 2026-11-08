import Foundation
import TasksDomain
import ActivityDomain
import AssistantDomain

/// One origin line of the «Al día» detail («Todoist: conectado», «Notion: sin configurar»).
public struct OrganizerOrigin: Equatable {
    public var name: String
    /// nil while the origin is configured; otherwise the reason it is off, shown as is.
    public var off: String?
    /// The engine cursor key whose errors belong to this line (`TaskSource.cursorKey`).
    public var cursorKey: String?
    public init(name: String, off: String? = nil, cursorKey: String? = nil) { self.name = name; self.off = off; self.cursorKey = cursorKey }
}

/// The organizer's services, built by `DesktopProduction` with the real adapters and by fixtures with fakes.
/// Every closure may be called off the main thread: they read files or the network.
public struct OrganizerServices {
    /// Organizer data (tasks, routines, close-day state). Never the session ledger's `state.json`.
    public var directory: URL
    public var sources: [TaskSource]
    public var origins: [OrganizerOrigin]
    /// Mac usage intervals of a range (local log).
    public var macUsage: @Sendable (Date, Date) -> [UsageInterval]
    /// iPhone usage since a date, or why it is unavailable.
    public var iPhoneUsage: @Sendable (Date) -> Result<[UsageInterval], OrganizerUnavailable>
    public var calendar: Calendar
    /// Seconds between task refreshes while the app runs.
    public var refreshInterval: TimeInterval
    /// The local AI (isolated Claude Code CLI in production).
    public var assistant: OrganizerAssistant
    public init(directory: URL, sources: [TaskSource], origins: [OrganizerOrigin],
                macUsage: @escaping @Sendable (Date, Date) -> [UsageInterval] = { _, _ in [] },
                iPhoneUsage: @escaping @Sendable (Date) -> Result<[UsageInterval], OrganizerUnavailable> = { _ in .success([]) },
                calendar: Calendar = .current, refreshInterval: TimeInterval = 60,
                assistant: OrganizerAssistant = OrganizerAssistant(unavailable: { .cliMissing }, send: { _, _, _, _ in throw AssistantUnavailable.cliMissing })) {
        self.directory = directory; self.sources = sources; self.origins = origins; self.macUsage = macUsage
        self.iPhoneUsage = iPhoneUsage; self.calendar = calendar; self.refreshInterval = refreshInterval
        self.assistant = assistant
    }
}

/// A reading that is not available, with the text the status detail shows.
public struct OrganizerUnavailable: Error, Equatable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// The AI: a cheap availability check and one streamed turn. Its reply is untrusted data parsed by `ProposalParser`.
public struct OrganizerAssistant {
    public var unavailable: @Sendable () -> AssistantUnavailable?
    public var send: @Sendable (AssistantFlow, AssistantContext, [AssistantMessage], @escaping @Sendable (String) -> Void) async throws -> AssistantReply
    public init(unavailable: @escaping @Sendable () -> AssistantUnavailable?,
                send: @escaping @Sendable (AssistantFlow, AssistantContext, [AssistantMessage], @escaping @Sendable (String) -> Void) async throws -> AssistantReply) {
        self.unavailable = unavailable; self.send = send
    }
}
