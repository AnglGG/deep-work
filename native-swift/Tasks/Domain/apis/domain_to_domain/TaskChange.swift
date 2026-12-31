import Foundation

public enum TaskChange: Codable, Hashable {
    case complete
    case uncomplete
    case setDue(TaskDue?)
    case setTitle(String)
    case setEstimate(Int?)
    /// 1 (most urgent) … 4 (none), as Todoist's apps show it.
    case setPriority(Int)
    case setLabel(String, add: Bool)
    /// Restores an exact origin status (`TaskItem.status`): the undo of a status write in Notion.
    case setStatus(String)
    /// He takes a task of nobody's; from the board's «someday» status (Backlog) it also goes to the open one, or it would hide in «Más adelante».
    case take
    /// The undo of a take: nobody's again, with the status it had.
    case leave(status: String?)
    /// `parent` is the local id of an existing task. `place` puts it inside its origin: a Todoist project id (with
    /// «/section id»), the value of a Notion board's project property («Estudio»), or `TaskRepeat.yearly` for a reminder of every year. nil: the origin's default list.
    /// `link`: kept in the new task's notes (`TaskLink`). `repeats`: how often it comes back (`TaskRule.text`), from `due` on.
    case create(title: String, due: TaskDue?, origin: TaskOrigin, parent: String?, place: String? = nil, link: String? = nil, repeats: String? = nil)
    /// To another list. `place` as in `create`; inside its own origin it is one more field, and to another one the task is made there
    /// and then taken away from here, keeping its local id (`TaskSyncEngine.relocate`).
    case move(to: TaskOrigin, place: String?)
    /// Notion sends the page to its trash; Todoist deletes the task (with its subtasks and comments).
    case delete
    /// Undo of a delete: Notion takes the page out of the trash; Todoist creates this copy again, with a new id.
    case restore(TaskItem)
}

/// The one field a change touches, as observed or as targeted. Conflicts compare only this field.
public enum TaskFieldValue: Codable, Hashable {
    case completed(Bool)
    case due(TaskDue?)
    case title(String)
    case estimate(Int?)
    case priority(Int)
    case label(String, present: Bool)
    case exists(Bool)
    case status(String?)
    case claim(TaskClaim?)
    case place(TaskOrigin, String?)
}

extension TaskChange {
    public var target: TaskFieldValue {
        switch self {
        case .complete: .completed(true)
        case .uncomplete: .completed(false)
        case let .setDue(due): .due(due)
        case let .setTitle(title): .title(title)
        case let .setEstimate(minutes): .estimate(minutes)
        case let .setPriority(value): .priority(value)
        case let .setLabel(label, add): .label(label, present: add)
        case let .setStatus(status): .status(status)
        case .take: .claim(nil)
        case .leave: .claim(.free)
        case let .move(origin, place): .place(origin, place)
        case .create, .restore: .exists(true)
        case .delete: .exists(false)
        }
    }

    public func value(of item: TaskItem?) -> TaskFieldValue {
        guard let item else { return .exists(false) }
        switch self {
        case .complete, .uncomplete: return .completed(item.completed)
        case .setDue: return .due(item.due)
        case .setTitle: return .title(item.title)
        case .setEstimate: return .estimate(item.estimateMinutes)
        case .setPriority: return .priority(item.priority)
        case let .setLabel(label, _): return .label(label, present: item.labels.contains(label))
        case .setStatus: return .status(item.status)
        case .take, .leave: return .claim(item.claim)
        case .move: return .place(item.origin, item.placeID ?? item.project)
        case .create, .delete, .restore: return .exists(true)
        }
    }

    /// Which field the change touches; two writes conflict only on the same field.
    var field: String {
        switch self {
        case .complete, .uncomplete: "completed"
        case .setDue: "due"
        case .setTitle: "title"
        case .setEstimate: "estimate"
        case .setPriority: "priority"
        case let .setLabel(label, _): "label:" + label
        case .setStatus: "status"
        case .take, .leave: "claim"
        case .move: "place"
        case .create, .delete, .restore: "exists"
        }
    }

    /// The change that restores `before`; nil for a create (undone by discarding the created task) and a delete
    /// (undone with `.restore` of the copy sent from).
    func inverse(restoring before: TaskFieldValue) -> TaskChange? {
        switch before {
        case let .completed(done): done ? .complete : .uncomplete
        case let .due(due): .setDue(due)
        case let .title(title): .setTitle(title)
        case let .estimate(minutes): .setEstimate(minutes)
        case let .priority(value): .setPriority(value)
        case let .label(label, present): .setLabel(label, add: present)
        case let .status(status): status.map { .setStatus($0) }
        // The status it had is not in here: `TaskSyncEngine.undoWrite` puts it back.
        case let .claim(claim): claim == .free ? .leave(status: nil) : nil
        case let .place(origin, place): .move(to: origin, place: place)
        case .exists: nil
        }
    }

    public func applied(to item: TaskItem) -> TaskItem {
        var item = item
        switch self {
        case .complete: item.completed = true
        case .uncomplete: item.completed = false
        case let .setDue(due): item.due = due
        case let .setTitle(title): item.title = title
        case let .setEstimate(minutes): item.estimateMinutes = minutes
        case let .setPriority(value): item.priority = value
        case let .setLabel(label, add):
            item.labels.removeAll { $0 == label }
            if add { item.labels.append(label) }
        case let .setStatus(status): item.status = status
        case .take: item.claim = nil; item.labels.removeAll { $0 == TaskLabels.someday }
        case let .leave(status): item.claim = .free; if let status { item.status = status }
        // Its list's name is only known when it is read.
        case let .move(origin, place): if case .notion = origin { item.project = place ?? "" } else { item.placeID = place }
        case .create, .delete, .restore: break
        }
        return item
    }
}
