import Foundation
import CaptureDomain
import CaptureUI
import CaptureAdapter
import CaptureDomain
import TasksDomain
import TasksAdapter

/// One origin line of the «Al día» detail («Todoist: conectado», «Notion: sin configurar»).
public struct OrganizerOrigin: Equatable {
    public var name: String
    /// nil while the origin is configured; otherwise the reason it is off, shown as is.
    public var off: String?
    /// The engine cursor key whose errors belong to this line (`TaskSource.cursorKey`).
    public var cursorKey: String?
    /// Off because its token or its settings could not be read: it may well have tasks.
    public var locked = false
    public init(name: String, off: String? = nil, cursorKey: String? = nil) { self.name = name; self.off = off; self.cursorKey = cursorKey }
    init(name: String, locked reason: String) { self.init(name: name, off: reason); locked = true }
}

/// The organizer's services, built by `DesktopProduction` with the real adapters and by fixtures with fakes.
/// Every closure may be called off the main thread: they read files or the network.
public struct OrganizerServices {
    /// Organizer data (tasks, routines, organizer state). Never the session ledger's `state.json`.
    public var directory: URL
    public var sources: [TaskSource]
    /// nil until `configure` has read them: nothing says yet whether there is one.
    public var origins: [OrganizerOrigin]?
    public var calendar: Calendar
    /// Seconds between task refreshes while the app runs.
    public var refreshInterval: TimeInterval
    /// How a write waits before it is tried again; shorter in fixtures, whose origins answer at once.
    var pause: (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    /// Where ⌘K creates tasks; nil when no origin is connected.
    public var createIn: OrganizerDestination?
    /// Every place new tasks can go (Ajustes › «Las tareas nuevas van a»); `createIn` is one of them.
    public var destinations: [OrganizerDestination] = []
    /// Notes the app in front when the capture opens and returns how to read its page, file or message; nil: nothing to
    /// read. nil in fixtures.
    public var frontPage: @MainActor () -> (@Sendable () async -> CaptureLink?)? = { nil }
    /// The permissions `frontPage` needs, for Ajustes; nil in fixtures.
    public var frontPermits: (any FrontPermitting)?
    /// Who reads what he says whole, and how it is asked: nil, or no answer, and it stays as he said it. nil in fixtures.
    public var reader: CaptureReader?
    public var ask: @Sendable (Data) async -> Data? = { _ in nil }
    /// Listens until it is over, with all that has been said each time; `stop` from the same button. nil: there is no microphone here.
    public var listen: CaptureListening?
    /// Reminders' access in words for Ajustes when it is not granted; nil when it is (or in fixtures).
    public var remindersStatus: () -> String? = { nil }
    /// Notion workspaces of `organizer.json` (one token field each in Ajustes); empty when Notion is not configured.
    public var notionWorkspaces: [String] = []
    /// The projects of `organizer.json` and that file: read before the window shows, without the keychain. nil in fixtures.
    var savedProjects: (() -> (catalog: ProjectCatalog, file: URL))?
    /// Reads `organizer.json` and the keychain. The organizer calls it once at start on a background queue and then
    /// replaces `sources`, `origins`, `createIn` and `notionWorkspaces`; nil when they are given up front.
    public var configure: (@Sendable () -> OrganizerConfigured)?
    /// Folder shared with Gestor by Syncthing (`organizador/omb`), where Gestor leaves the day's list. Nothing reads it
    /// yet: the day's list will. nil in fixtures.
    public var planFolder: URL?
    /// Saves a token Ángel typed in Ajustes (keychain in production). Never called without an explicit «Guardar».
    public var saveToken: (OrganizerToken, String) throws -> Void = { _, _ in }
    /// HTTP for Ajustes › «Conectar Notion» (real in production). nil in fixtures: «Comprobar» then answers as offline.
    public var notionTransport: TaskTransport?
    public init(directory: URL, sources: [TaskSource], origins: [OrganizerOrigin]?,
                calendar: Calendar = .current, refreshInterval: TimeInterval = 60) {
        self.directory = directory; self.sources = sources; self.origins = origins
        self.calendar = calendar; self.refreshInterval = refreshInterval
    }
}

/// The origins one configuration read gives.
public struct OrganizerConfigured: @unchecked Sendable {
    public var sources: [TaskSource]
    public var origins: [OrganizerOrigin]
    public var createIn: OrganizerDestination?
    public var notionWorkspaces: [String]
    /// Every place new tasks can go, `createIn` first.
    public var destinations: [OrganizerDestination] = []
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
