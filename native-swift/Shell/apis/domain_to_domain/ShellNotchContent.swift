import AppKit

/// Tabs of the open notch. «Bloque» exists only while a session runs or is paused.
public enum ShellNotchTab: String, CaseIterable { case block, tasks, awake }

/// «Despierto»: what the notch's keep-awake tab shows. Composition fills it (texts from `PowerUI`); nil hides the tab.
public struct ShellNotchKeepAwake: Equatable {
    public static let title = "Mantener despierto"
    public static let displaySleepsTitle = "Dejar que la pantalla se apague"
    public var on = false
    /// «Apagado · el Mac duerme como siempre», «Activo · hasta las 15:40».
    public var status = ""
    /// «Sin límite», «30 min», «1 h»…; a press picks one and turns it on.
    public var durations: [String] = []
    /// The chosen duration: filled while on, outlined while off (what the switch will use).
    public var selected = 0
    public var displaySleeps = false
    /// The lid line, or why the Mac is back to sleeping.
    public var note = ""
    public var noteWarns = false
    public init(on: Bool = false, status: String = "", durations: [String] = [], selected: Int = 0, displaySleeps: Bool = false,
                note: String = "", noteWarns: Bool = false) {
        self.on = on; self.status = status; self.durations = durations; self.selected = selected
        self.displaySleeps = displaySleeps; self.note = note; self.noteWarns = noteWarns
    }
}

/// One task row of the notch's «Tareas» tab, already chosen and ordered by the organizer.
public struct ShellNotchTask: Equatable {
    public var id: String
    public var title: String
    /// «Bazar · Todoist · 45 min», or «hace 25 min» for a done task.
    public var detail: String
    public var done: Bool
    /// The project's color; nil draws a neutral circle.
    public var tint: NSColor?
    /// The origin refused the last change (a delete): shown on its own line under the row's title and detail.
    public var error: String?
    public init(id: String, title: String, detail: String, done: Bool, tint: NSColor? = nil, error: String? = nil) {
        self.id = id; self.title = title; self.detail = detail; self.done = done; self.tint = tint; self.error = error
    }
}

/// «title · borrada» or «title · hecha» with «Deshacer» (`ShellNotchEvents.undo`), right after a change made from the
/// notch: in Tareas' footer and, in a session, in Bloque in place of «Después».
public struct ShellNotchUndoNotice: Equatable {
    /// What happened: «borrada», «hecha».
    public var text: String
    /// The task's title, shown first and stronger than the text.
    public var detail: String
    public init(text: String, detail: String = "") { self.text = text; self.detail = detail }
}

/// What the notch's tabs show. Composition pushes it; the view redraws only what changed.
public struct ShellNotchFeed: Equatable {
    public var tasks: [ShellNotchTask] = []
    /// What `tasks` empty means: nil says nothing (they were not read yet), and only a list that was read is «Nada para hoy».
    public var nothing: String?
    public static let nothingToday = "Nada para hoy"
    /// Open tasks that did not fit in `tasks`.
    public var moreTasks = 0
    public var canCreate = false
    /// Bloque: the task being worked on, when it is not already the session's title.
    public var blockTask: String?
    /// Bloque: the checklist of the block in progress (its circle completes a task). Pass it whole: the view shows the
    /// active task first, then the pending ones, then the done ones, at most `blockTaskLimit` rows, and «y N más» unfolds
    /// the whole list in place (scrolling inside the panel). `moreBlockTasks` counts tasks left out of `blockTasks`: they
    /// are only counted («+N más en Deep Work»), never reachable from the notch.
    public var blockTasks: [ShellNotchTask] = []
    public var moreBlockTasks = 0
    public static let blockTaskLimit = 4
    /// Bloque: what comes next today, «16:00 · Escribir memoria»; nil when nothing does.
    public var nextBlock: String?
    /// Tareas: the id of the task being worked on; its row says «Ahora».
    public var activeTaskID: String?
    public var switchTitle: String?
    /// The title of the meeting to join now: «Unirse» in the tab bar, on every tab; nil hides it.
    public var join: String?
    /// The running block's sky, from its start to now (`DayColor`): its bar takes the whole of it, its ring the last. Empty: white.
    public var sky: [NSColor] = []
    /// The last change made from the notch (a delete, a completion), still undoable: shown in Tareas' footer and in
    /// Bloque in place of «Después»; nil hides it. Composition clears it after its time (8 s) or once `undo` runs.
    public var undo: ShellNotchUndoNotice?
    /// «Despierto» tab; nil hides it.
    public var keepAwake: ShellNotchKeepAwake?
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
    /// «Cambiar a esta tarea» (`ShellNotchFeed.switchTitle`) on an open task that is not the active one: Tareas' switch on
    /// a hovered or focused row, Bloque's click on a pending row's title, S on a focused row and VoiceOver's custom action
    /// in both tabs. The block works on that task now. Nil (or no `switchTitle`) offers none.
    public var switchTask: ((String) -> Void)?
    /// Tareas' bin on a hovered row: deletes the task in its origin. Nil hides it.
    public var delete: ((String) -> Void)?
    /// «Deshacer» of `ShellNotchFeed.undo` (either tab): reverts the change it names.
    public var undo: () -> Void = {}
    /// «Unirse» of `ShellNotchFeed.join`.
    public var join: () -> Void = {}
    /// «Despierto»: the switch (on/off), a duration chip (its index; turns it on) and «Dejar que la pantalla se apague».
    public var keepAwakeSwitch: (Bool) -> Void = { _ in }
    public var keepAwakeDuration: (Int) -> Void = { _ in }
    public var keepAwakeDisplaySleeps: (Bool) -> Void = { _ in }
    public init() {}
}
