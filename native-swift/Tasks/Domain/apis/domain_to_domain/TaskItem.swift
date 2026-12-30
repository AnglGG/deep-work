import Foundation

/// Where a task lives. Notion origins name the workspace (one integration token each) and the database; Reminders is
/// the «Deep Work» list of Apple Reminders.
public enum TaskOrigin: Codable, Hashable {
    case todoist
    case notion(workspace: String, database: String)
    case reminders

    var key: String {
        switch self {
        case .todoist: "todoist"
        case let .notion(workspace, database): "notion/\(workspace)/\(database)"
        case .reminders: "reminders"
        }
    }
}

/// A day ("yyyy-MM-dd") and an optional local time ("HH:mm").
public struct TaskDue: Codable, Hashable {
    public var date: String
    public var time: String?
    public init(date: String, time: String? = nil) { self.date = date; self.time = time }
}

/// Bucket labels kept in the origin: Todoist labels as is; Notion maps its configured status values to them.
public enum TaskLabels {
    public static let someday = "algun-dia"
    public static let waiting = "esperando"
}

/// Whose a task of a shared board is, when it is not his: nobody's («Sin asignar», he may take it) or somebody else's.
public enum TaskClaim: String, Codable { case free, other }

/// The `place` of a reminder created to come back every year (birthdays), and the `repeats` it is read back with.
public enum TaskRepeat { public static let yearly = "yearly" }

public struct TaskItem: Codable, Hashable, Identifiable {
    /// Local Deep Work id, stable across syncs and restarts.
    public var id: String
    public var origin: TaskOrigin
    public var originID: String
    public var title: String
    public var project: String
    /// 1 is the most urgent, 4 the default.
    public var priority: Int
    public var labels: [String]
    public var due: TaskDue?
    public var estimateMinutes: Int?
    /// Local id of the parent task, resolved from `parentOriginID` when merged into the cache.
    public var parentID: String?
    public var parentOriginID: String?
    public var completed: Bool
    /// Raw value of the one origin property that holds completion and the someday/waiting buckets together
    /// (Notion status); nil where they are separate fields (Todoist). Conflicts and undo treat it as one field.
    public var status: String?
    /// Origin version: Todoist `updated_at`, Notion `last_edited_time`.
    public var version: String
    public var postponedCount: Int
    public var url: String
    /// Where the origin keeps the task, to put a deleted one back: Todoist «project_id» or «project_id/section_id».
    public var placeID: String?
    /// When a done task was closed (ISO 8601): Todoist `completed_at`; for Notion, the last edit of a done page.
    public var completedAt: String?
    /// The day the task must be done by ("yyyy-MM-dd"), separate from `due` (the planned day): Todoist `deadline`.
    /// Read-only here: nothing in Deep Work writes or moves it.
    public var deadline: String?
    /// How the origin repeats it: `TaskRepeat.yearly` for a yearly reminder, any other text otherwise (Todoist «every day»);
    /// nil when it does not repeat. Read-only, except a yearly reminder made through `TaskChange.create(…place:)`.
    public var repeats: String?
    /// The language of those words (Todoist `lang`): needed to say them again.
    public var repeatsLanguage: String?
    /// The task's description as plain text: Todoist `description`, read with every sync. Notion keeps it in the page body,
    /// read only when its card opens (`TaskSource.notes`), so a Notion task carries nil here. Written only when the task is created, with its link.
    /// Optional, so caches written before it existed still decode.
    public var notes: String?
    /// The link saved with the task when its origin does not read it back with each sync (Notion).
    public var keptLink: String?
    /// nil: his, as every task of a list only he uses. What is not his never mixes with his tasks (`TaskSyncEngine.Photo`).
    public var claim: TaskClaim?

    public init(id: String = "", origin: TaskOrigin, originID: String, title: String, project: String = "", priority: Int = 4,
                labels: [String] = [], due: TaskDue? = nil, estimateMinutes: Int? = nil, parentID: String? = nil,
                parentOriginID: String? = nil, completed: Bool = false, status: String? = nil, version: String, postponedCount: Int = 0,
                url: String = "") {
        self.id = id; self.origin = origin; self.originID = originID; self.title = title; self.project = project
        self.priority = priority; self.labels = labels; self.due = due; self.estimateMinutes = estimateMinutes
        self.parentID = parentID; self.parentOriginID = parentOriginID; self.completed = completed; self.status = status
        self.version = version; self.postponedCount = postponedCount; self.url = url
    }
}
