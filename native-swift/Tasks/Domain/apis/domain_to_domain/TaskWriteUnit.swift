import Foundation

public enum TaskWriteState: Codable, Hashable {
    /// Not sent yet, or waiting for a retry with the same operation id.
    case pending
    case applied
    /// The field changed in the origin since confirmation (or an edit interleaved with the write);
    /// carries the value seen in the origin so the previous value stays visible. Never overwritten.
    case conflict(TaskFieldValue?)
    /// Of earlier versions: the target due moment had already passed when it was about to be sent.
    case expired
    /// Per-item error: deleted, forbidden, missing property, revoked token. Not retried.
    case failed(String)
    /// The origin may have applied it (Notion create). Never retried automatically.
    case uncertain
    /// Reconciled: the uncertain create was not found in the origin. It is never sent again.
    case unconfirmed
    /// Undone before it was ever applied.
    case cancelled
}

public enum TaskUndoState: Codable, Hashable {
    /// «Deshaciendo…»: waiting for connection or for an uncertain request window.
    case pending
    case undone
    /// The task changed after Deep Work wrote it; nothing is reverted.
    case conflict
    case failed(String)
}

public struct TaskWrite: Codable, Hashable {
    public var operationID: String
    /// Local task id; for a create it is the new task's id (also its operation id).
    public var taskID: String
    public var change: TaskChange
    /// Field value seen at confirmation.
    public var before: TaskFieldValue?
    /// The earlier writes of the same field, or the one that makes the task, still on their way at confirmation: what they leave is Deep Work's own.
    public var behind: [String]?
    /// Completing one that repeats: the date it was asked for. Later by the time it leaves, somebody else has done it or put it off.
    public var asked: TaskDue?
    public var state: TaskWriteState = .pending
    /// Origin id of the task, recorded for creates once known.
    public var originID: String?
    public var appliedVersion: String?
    public var sentAt: Date?
    /// When its origin was seen to have it: hours after it was first sent, with no network. nil: not yet, or from a version before.
    public var appliedAt: Date?
    /// The task as read right before the update last left: a target seen after a lost answer is Deep Work's own
    /// only if nothing else moved since.
    public var sentFrom: TaskItem?
    /// A delete: the open subtasks it had, nearest first. Todoist takes them away with it.
    public var sentWith: [Gone]?
    public struct Gone: Codable, Hashable {
        public var item: TaskItem
        /// The request that brings it back, the same each time it is tried, and the id it got.
        public var operationID = UUID().uuidString, made: String?
        /// Its origin did not take it again.
        public var lost: Bool?
    }
    /// Brought back without these.
    public var missing: Int { undo == .undone ? sentWith?.filter { $0.lost == true }.count ?? 0 : 0 }
    public var lastError: String?
    public var undo: TaskUndoState?
    public var undoOperationID: String?
    /// Set before the undo request first leaves: a later pass knows it may already have reached the origin.
    public var undoSentAt: Date?
    /// Someone edited the task outside Deep Work after this write: its undo is refused from then on.
    public var changedOutside: Bool?
    /// Undoing a move to another origin: the id the task got back in the one it came from.
    public var backID: String?

    /// `taskID` is ignored for `.create`, which mints a new local id.
    public init(_ change: TaskChange, taskID: String? = nil) {
        let id = UUID().uuidString
        operationID = id
        if case .create = change { self.taskID = id } else { self.taskID = taskID ?? "" }
        self.change = change
    }

    /// The link a create puts in the new task's notes.
    var link: String? { if case let .create(_, _, _, _, _, link, _) = change { link } else { nil } }
    var isCreate: Bool { if case .create = change { true } else { false } }
    /// Where a move takes it.
    var destination: TaskOrigin? { if case let .move(origin, _) = change { origin } else { nil } }
    var isDelete: Bool { if case .delete = change { true } else { false } }
}

/// A confirmed set of changes: its writes go in order and nothing of it is sent if any pre-check fails.
public struct TaskWriteUnit: Codable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var writes: [TaskWrite]
    public var dependsOn: [String]
    public var confirmedAt: Date?
    /// Unapplied prerequisites, persisted so «en espera de …» survives a restart.
    public var waitingOn: [String] = []
    /// Applied dependents that prevent undoing this unit («no se puede deshacer: depende de …»).
    public var undoBlockedBy: [String] = []

    public init(id: String = UUID().uuidString, title: String, writes: [TaskWrite], dependsOn: [String] = []) {
        self.id = id; self.title = title; self.writes = writes; self.dependsOn = dependsOn
    }

    /// It completed `task`, which repeats: open again on its next date, and that does not go back.
    public func movedOn(_ task: String) -> Bool {
        writes.contains { $0.taskID == task && $0.change == .complete && $0.state == .applied && $0.sentFrom?.repeats != nil }
    }
    public var status: TaskUnitStatus {
        if !undoBlockedBy.isEmpty { return .undoBlocked(by: undoBlockedBy) }
        let undos = writes.compactMap(\.undo)
        if !undos.isEmpty {
            if undos.contains(where: { if case .failed = $0 { true } else { $0 == .conflict } }) { return .undoConflict }
            return undos.contains(.pending) ? .undoing : .undone
        }
        if writes.allSatisfy({ $0.state == .cancelled }) { return .undone }
        if !waitingOn.isEmpty { return .waiting(on: waitingOn) }
        let states = writes.map(\.state)
        if states.allSatisfy({ $0 == .applied }) { return .applied }
        let blocking: TaskUnitStatus? =
            states.contains(where: { if case .conflict = $0 { true } else { false } }) ? .conflict :
            states.contains(.expired) ? .expired :
            states.contains(where: { if case .failed = $0 { true } else { false } }) ? .failed :
            states.contains(.uncertain) ? .uncertain :
            states.contains(.unconfirmed) ? .unconfirmed : nil
        // A stopped write wins over «a medias»: its unit is not resumed; the writes say what already applied.
        return blocking ?? (states.contains(.applied) ? .partial : .pending)
    }
}

public enum TaskUnitStatus: Hashable {
    case pending, applied
    /// «Guardado a medias»: some writes applied, others pending or stopped.
    case partial
    case waiting(on: [String])
    case conflict, expired, failed, uncertain, unconfirmed
    case undoing, undone, undoConflict
    case undoBlocked(by: [String])

    /// Still has work the engine will send on `resume()`.
    public var isPending: Bool {
        switch self {
        case .pending, .partial, .waiting, .undoing: true
        default: false
        }
    }
}
