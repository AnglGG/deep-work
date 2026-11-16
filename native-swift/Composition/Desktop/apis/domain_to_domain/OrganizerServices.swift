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
    /// Where ⌘K creates tasks; nil when no origin is connected.
    public var createIn: OrganizerDestination?
    /// Notion workspaces of `organizer.json` (one token field each in Ajustes); empty when Notion is not configured.
    public var notionWorkspaces: [String] = []
    /// Reads `organizer.json` and the keychain. The organizer calls it once at start on a background queue and then
    /// replaces `sources`, `origins`, `createIn` and `notionWorkspaces`; nil when they are given up front.
    public var configure: (@Sendable () -> OrganizerConfigured)?
    /// The free chat's planning notes and recent meetings (files and Notion in production); read off the main thread
    /// each time the chat opens.
    public var reference: @Sendable (Date) async -> AssistantReference = { _ in AssistantReference() }
    /// Folder shared with Gestor by Syncthing (`organizador/omb`): today's plan in `propuestas/`, receipts in
    /// `recibos/`. nil: no plan is read.
    public var planFolder: URL?
    /// Saves a token Ángel typed in Ajustes (keychain in production). Never called without an explicit «Guardar».
    public var saveToken: (OrganizerToken, String) throws -> Void = { _, _ in }
    /// «Repaso del día» opens by itself the first time each day is shown (the installed app); fixtures opt in.
    public var opensDayReview = false
    /// T3's agent turns, visits and Ángel's messages in a range (read-only `statev2.sqlite` in production); nil: no
    /// T3, so «En marcha» shows no agents and the review no agent figures.
    var agents: (@Sendable (Date, Date) -> Result<T3Agents, T3WorkReader.Failure>)?
    /// Changes whenever T3 writes (`T3AgentReader.stamp`); nil: read every time.
    var agentsStamp: (@Sendable () -> String?)?
    /// T3's own link to a thread («t3code://threads/<entorno>/<hilo>»); nil when it cannot be built.
    var agentLink: (String) -> URL? = { _ in nil }
    public init(directory: URL, sources: [TaskSource], origins: [OrganizerOrigin],
                macUsage: @escaping @Sendable (Date, Date) -> [UsageInterval] = { _, _ in [] },
                iPhoneUsage: @escaping @Sendable (Date) -> Result<[UsageInterval], OrganizerUnavailable> = { _ in .success([]) },
                calendar: Calendar = .current, refreshInterval: TimeInterval = 60,
                assistant: OrganizerAssistant = OrganizerAssistant(unavailable: { .cliMissing }, send: { _, _, _, _, _ in throw AssistantUnavailable.cliMissing })) {
        self.directory = directory; self.sources = sources; self.origins = origins; self.macUsage = macUsage
        self.iPhoneUsage = iPhoneUsage; self.calendar = calendar; self.refreshInterval = refreshInterval
        self.assistant = assistant
    }
}

/// The origins one configuration read gives.
public struct OrganizerConfigured: @unchecked Sendable {
    public var sources: [TaskSource]
    public var origins: [OrganizerOrigin]
    public var createIn: OrganizerDestination?
    public var notionWorkspaces: [String]
    /// Projects of `organizer.json` and the file Ajustes writes them back to.
    var catalog = ProjectCatalog()
    var projectsFile: URL?
    /// nil keeps the services' own (fixtures give theirs up front).
    public var reference: (@Sendable (Date) async -> AssistantReference)?
    public init(sources: [TaskSource], origins: [OrganizerOrigin], createIn: OrganizerDestination? = nil, notionWorkspaces: [String] = []) {
        self.sources = sources; self.origins = origins; self.createIn = createIn; self.notionWorkspaces = notionWorkspaces
    }
}

/// What the free chat reads besides Deep Work's data, with why a part is missing («Reuniones: sin token»).
public struct AssistantReference: Sendable {
    public var notes: [AssistantNote] = []
    public var meetings: [AssistantMeeting] = []
    public var missing: [String] = []
    /// What Ángel wrote in T3 Code over his current and previous day.
    public var threads: [AssistantThread] = []
    public init(notes: [AssistantNote] = [], meetings: [AssistantMeeting] = [], missing: [String] = [], threads: [AssistantThread] = []) {
        self.notes = notes; self.meetings = meetings; self.missing = missing; self.threads = threads
    }
}

/// The origin new tasks go to, with the label ⌘K shows.
public struct OrganizerDestination {
    public var origin: TaskOrigin
    public var label: String
    public init(origin: TaskOrigin, label: String) { self.origin = origin; self.label = label }
}

/// Which token a settings field saves.
public enum OrganizerToken: Equatable {
    case todoist
    case notion(workspace: String)
}

/// A reading that is not available, with the text the status detail shows.
public struct OrganizerUnavailable: Error, Equatable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// The AI: a cheap availability check and one streamed turn. Its reply is untrusted data parsed by `ProposalParser`.
public struct OrganizerAssistant {
    /// One turn: flow, context, chat, then the text tokens and the «started reasoning» signal as they stream.
    public typealias Send = @Sendable (AssistantFlow, AssistantContext, [AssistantMessage], @escaping @Sendable (String) -> Void,
                                       @escaping @Sendable () -> Void) async throws -> AssistantReply
    public var unavailable: @Sendable () -> AssistantUnavailable?
    public var send: Send
    public init(unavailable: @escaping @Sendable () -> AssistantUnavailable?, send: @escaping Send) {
        self.unavailable = unavailable; self.send = send
    }
}
