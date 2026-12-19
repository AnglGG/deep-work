import Foundation
import TasksDomain
import ActivityDomain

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
    /// Organizer data (tasks, routines, organizer state). Never the session ledger's `state.json`.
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
    /// Where ⌘K creates tasks; nil when no origin is connected.
    public var createIn: OrganizerDestination?
    /// Notion workspaces of `organizer.json` (one token field each in Ajustes); empty when Notion is not configured.
    public var notionWorkspaces: [String] = []
    /// Reads `organizer.json` and the keychain. The organizer calls it once at start on a background queue and then
    /// replaces `sources`, `origins`, `createIn` and `notionWorkspaces`; nil when they are given up front.
    public var configure: (@Sendable () -> OrganizerConfigured)?
    /// Folder shared with Gestor by Syncthing (`organizador/omb`), where Gestor leaves the day's list. Nothing reads it
    /// yet: the day's list will. nil in fixtures.
    public var planFolder: URL?
    /// Bandeja móvil: the folder an iPhone Shortcut fills with captures (iCloud Drive › Deep Work › bandeja in
    /// production; read only if it exists, never created). nil in fixtures unless a check sets it.
    public var inboxFolder: URL?
    /// Saves a token Ángel typed in Ajustes (keychain in production). Never called without an explicit «Guardar».
    public var saveToken: (OrganizerToken, String) throws -> Void = { _, _ in }
    /// «Repaso del día» opens by itself the first time each day is shown (the installed app); fixtures opt in.
    public var opensDayReview = false
    public init(directory: URL, sources: [TaskSource], origins: [OrganizerOrigin],
                macUsage: @escaping @Sendable (Date, Date) -> [UsageInterval] = { _, _ in [] },
                iPhoneUsage: @escaping @Sendable (Date) -> Result<[UsageInterval], OrganizerUnavailable> = { _ in .success([]) },
                calendar: Calendar = .current, refreshInterval: TimeInterval = 60) {
        self.directory = directory; self.sources = sources; self.origins = origins; self.macUsage = macUsage
        self.iPhoneUsage = iPhoneUsage; self.calendar = calendar; self.refreshInterval = refreshInterval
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
    public init(sources: [TaskSource], origins: [OrganizerOrigin], createIn: OrganizerDestination? = nil, notionWorkspaces: [String] = []) {
        self.sources = sources; self.origins = origins; self.createIn = createIn; self.notionWorkspaces = notionWorkspaces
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
