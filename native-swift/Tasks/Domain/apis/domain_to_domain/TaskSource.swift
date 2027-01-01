import Foundation

/// One origin client (Todoist, or one Notion workspace with its databases). The engine owns retries,
/// conflicts and the ledger; a source only translates and classifies HTTP outcomes into `TaskSourceError`.
public protocol TaskSource: AnyObject {
    /// Stable key for this source's incremental cursor.
    var cursorKey: String { get }
    func handles(_ origin: TaskOrigin) -> Bool
    /// Changes since `cursor` (nil = full read). Items carry `parentOriginID`; local ids are assigned by the engine.
    func pull(cursor: String?) async throws -> TaskPull
    /// Current state right before or after a write; nil when the task no longer exists (deleted or archived).
    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem?
    /// Sends one write carrying the persisted operation id. Returns the origin id for a create.
    func apply(_ write: TaskSourceWrite) async throws -> String?
    /// Undo of a create made by Deep Work.
    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws
    /// Finds a create by its operation id, trusting only tasks this integration created after `since`.
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem?
    /// The origin ignores a second create with the same operation id (Todoist `uuid`), so a create whose answer was
    /// lost may be sent again. False (Notion): it stays uncertain until found by its operation id.
    var idempotentCreates: Bool { get }
    /// The description kept outside the synced fields (Notion page body), read on demand when a task's card opens:
    /// one request per call. nil where the description already comes with each sync (Todoist) or there is none.
    func notes(_ origin: TaskOrigin, originID: String) async throws -> String?
    /// Whether tasks of `origin` can carry a date (a Notion board without a date property cannot).
    func keepsDates(_ origin: TaskOrigin) -> Bool
    /// Whether a task made in it can come back by itself.
    func repeats(_ origin: TaskOrigin) -> Bool
    /// What a board calls its open status («Por hacer»), where a task taken from its Backlog goes; nil where there is none.
    func openStatus(_ origin: TaskOrigin) -> String?
    /// Whether its tasks can say `label` («Algún día», «Esperando»): a board without that status and Recordatorios cannot.
    func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool
}

extension TaskSource {
    public var idempotentCreates: Bool { false }
    public func notes(_ origin: TaskOrigin, originID: String) async throws -> String? { nil }
    public func keepsDates(_ origin: TaskOrigin) -> Bool { true }
    public func repeats(_ origin: TaskOrigin) -> Bool { false }
    public func openStatus(_ origin: TaskOrigin) -> String? { nil }
    public func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool { true }
}

public struct TaskPull {
    public var items: [TaskItem]
    /// Origin ids reported as deleted.
    public var removed: [String]
    public var cursor: String
    /// A full read: cached tasks of this source missing from `items` no longer exist.
    public var replacesAll: Bool
    public init(items: [TaskItem], removed: [String] = [], cursor: String, replacesAll: Bool = false) {
        self.items = items; self.removed = removed; self.cursor = cursor; self.replacesAll = replacesAll
    }
}

public struct TaskSourceWrite {
    public var operationID: String
    public var change: TaskChange
    public var origin: TaskOrigin
    /// nil only for a create.
    public var originID: String?
    public var parentOriginID: String?
    /// Local id of a task being created (Todoist `temp_id`, Notion «Deep Work id»).
    public var localID: String
    /// The task as read right before this write (nil for a create), e.g. for Todoist's full label list.
    public var current: TaskItem?
    public init(operationID: String, change: TaskChange, origin: TaskOrigin, originID: String?, parentOriginID: String? = nil,
                localID: String, current: TaskItem? = nil) {
        self.operationID = operationID; self.change = change; self.origin = origin
        self.originID = originID; self.parentOriginID = parentOriginID; self.localID = localID; self.current = current
    }
}

public enum TaskSourceError: Error, Equatable {
    /// No response (offline, timeout): retried with the same operation id.
    case network(String)
    /// It never left (no network, no server found): the origin has nothing of it, so even a create may go again.
    case unsent(String)
    /// 5xx or 429; `retryAfter` from the `Retry-After` header.
    case retryable(status: Int, retryAfter: TimeInterval?)
    /// Any other 4xx (deleted, forbidden, missing property, revoked token): per-item error, never retried.
    case rejected(status: Int, message: String)
    /// The origin may or may not have applied it (Notion create without a clear answer): never retried automatically.
    case uncertain(String)
}

extension TaskSourceError {
    /// Why an origin could not refresh, in words Ángel can act on (the sync detail shows it next to the origin).
    public var reason: String {
        switch self {
        case .network, .unsent: "sin conexión"
        case let .retryable(status, _): "el servicio no responde (\(status))"
        case .rejected(401, _): "el token no es válido: pégalo de nuevo en Ajustes"
        case .rejected(403, _), .rejected(404, _): "la conexión no tiene acceso a la base"
        case let .rejected(0, message): message
        case let .rejected(status, _): "rechazado (\(status))"
        case .uncertain: "respuesta incierta"
        }
    }

    var isRetryable: Bool {
        switch self {
        case .network, .unsent, .retryable: true
        case .rejected, .uncertain: false
        }
    }
}
