import AppKit

/// Tabs of the open notch. «Bloque» exists only while a session runs or is paused.
public enum ShellNotchTab: String, CaseIterable { case block, music, tasks, rhythm }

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

/// «Ritmo»: figures of the day. A nil value draws «—» (not known yet or nothing to measure).
public struct ShellNotchRhythm: Equatable {
    public var tasksDone = 0
    public var tasksTotal = 0
    /// iPhone minutes today, from Screen Time (it can arrive late).
    public var phoneMinutes: Int?
    public init(tasksDone: Int = 0, tasksTotal: Int = 0, phoneMinutes: Int? = nil) {
        self.tasksDone = tasksDone; self.tasksTotal = tasksTotal; self.phoneMinutes = phoneMinutes
    }
}

/// What macOS reports as playing, in any app. `artwork` is already scaled down for the notch.
public struct ShellNowPlaying: Equatable {
    public var title: String
    public var artist: String
    public var app: String
    public var playing: Bool
    public var duration: Double?
    /// Elapsed seconds at `timestamp`; the view extrapolates while playing.
    public var elapsed: Double
    public var timestamp: Date
    public var artwork: NSImage?
    /// Average color of the artwork, for the tab's tint.
    public var tint: NSColor?
    public init(title: String, artist: String = "", app: String = "", playing: Bool, duration: Double? = nil, elapsed: Double = 0,
                timestamp: Date = Date(), artwork: NSImage? = nil, tint: NSColor? = nil) {
        self.title = title; self.artist = artist; self.app = app; self.playing = playing; self.duration = duration
        self.elapsed = elapsed; self.timestamp = timestamp; self.artwork = artwork; self.tint = tint
    }
    public func elapsed(at date: Date) -> Double {
        let value = playing ? elapsed + date.timeIntervalSince(timestamp) : elapsed
        return min(max(0, value), duration ?? .greatestFiniteMagnitude)
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.artist == b.artist && a.app == b.app && a.playing == b.playing && a.duration == b.duration
            && a.elapsed == b.elapsed && a.timestamp == b.timestamp && a.artwork === b.artwork
    }
}

public enum ShellMediaCommand: Equatable { case toggle, next, previous }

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
    public var rhythm = ShellNotchRhythm()
    public var nowPlaying: ShellNowPlaying?
    /// Bloque: the task being worked on, when it is not already the session's title.
    public var blockTask: String?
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
    public var media: (ShellMediaCommand) -> Void = { _ in }
    /// The notch opened on `tab` (composition refreshes «Ritmo» only then).
    public var opened: (ShellNotchTab) -> Void = { _ in }
    /// Bloque's «Descartar»: the session goes without recording any time. Nil hides the button.
    public var discard: (() -> Void)?
    /// Tareas' bin on a hovered row: deletes the task in its origin. Nil hides it.
    public var switchTask: ((String) -> Void)?
    public var delete: ((String) -> Void)?
    /// «Deshacer» of `ShellNotchFeed.tasksUndo`: brings the deleted task back.
    public var undoDelete: () -> Void = {}
    public init() {}
}
