import AppKit

/// Tabs of the open notch. «Bloque» exists only while a session runs or is paused.
public enum ShellNotchTab: String, CaseIterable { case block, tasks }

/// One task row of the notch's «Tareas» tab, already chosen and ordered by the organizer.
public struct ShellNotchTask: Equatable {
    public var id: String
    public var title: String
    /// «Budgy · Todoist · 45 min», or «hace 25 min» for a done task.
    public var detail: String
    public var done: Bool
    /// The project's color; nil draws a neutral circle.
    public var tint: NSColor?
    /// The origin refused the last change (a delete): shown in place of the detail, in the error colour.
    public var error: String?
    public init(id: String, title: String, detail: String, done: Bool, tint: NSColor? = nil, error: String? = nil) {
        self.id = id; self.title = title; self.detail = detail; self.done = done; self.tint = tint; self.error = error
    }
}

/// «title · borrada» in Tareas' footer right after its bin, with «Deshacer» (`ShellNotchEvents.undoDelete`).
public struct ShellNotchUndoNotice: Equatable {
    public var text: String
    /// The deleted task's title, shown first and stronger than the text.
    public var detail: String
    public init(text: String, detail: String = "") { self.text = text; self.detail = detail }
}

/// What the notch's tabs show. Composition pushes it; the view redraws only what changed.
public struct ShellNotchFeed: Equatable {
    public var tasks: [ShellNotchTask] = []
    /// Open tasks that did not fit in `tasks`.
    public var moreTasks = 0
    public var canCreate = false
    /// Bloque: the task being worked on, when it is not already the session's title.
    public var blockTask: String?
    /// Bloque: the checklist of the block in progress (its circle completes a task). Best passed whole: the view shows the
    /// active task first, then the pending ones, then the done ones, at most `blockTaskLimit` rows, and «y N más» counts
    /// the rest. `moreBlockTasks` counts tasks left out of `blockTasks` (added to that count).
    public var blockTasks: [ShellNotchTask] = []
    public var moreBlockTasks = 0
    public static let blockTaskLimit = 4
    /// Bloque: what comes next today, «16:00 · Escribir memoria»; nil when nothing does.
    public var nextBlock: String?
    /// Tareas: the id of the task being worked on; its row says «Ahora».
    public var activeTaskID: String?
    public var switchTitle: String?
    /// Tareas: the last delete, still undoable; nil hides the notice.
    public var tasksUndo: ShellNotchUndoNotice?
    public init() {}
}

/// Answers of the notch's tabs. Each runs on the main thread.
public struct ShellNotchEvents {
    public var complete: (String) -> Void = { _ in }
    public var create: (String) -> Void = { _ in }
    /// The notch opened on `tab`.
    public var opened: (ShellNotchTab) -> Void = { _ in }
    /// Bloque's «Descartar»: the session goes without recording any time. Nil hides the button.
    public var discard: (() -> Void)?
    /// Bloque's «+15 min»: the block in progress gets a quarter of an hour more. Nil hides the button.
    public var extend: (() -> Void)?
    /// Tareas' bin on a hovered row: deletes the task in its origin. Nil hides it.
    public var switchTask: ((String) -> Void)?
    public var delete: ((String) -> Void)?
    /// «Deshacer» of `ShellNotchFeed.tasksUndo`: brings the deleted task back.
    public var undoDelete: () -> Void = {}
    public init() {}
}
