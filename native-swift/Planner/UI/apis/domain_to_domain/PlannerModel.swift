import AppKit

/// Visible range of the planner calendar.
public enum PlannerMode: CaseIterable, Equatable {
    case day, threeDays, week
    public var days: Int { switch self { case .day: 1; case .threeDays: 3; case .week: 7 } }
    public var title: String { switch self { case .day: "Día"; case .threeDays: "3 días"; case .week: "Semana" } }
}

/// Kind of work, as declared when planning or starting a session.
public enum PlannerDepth: Equatable { case deep, shallow }

/// One thing drawn on the calendar. Times are absolute; minutes come from the caller, never from the geometry.
public struct PlannerItem: Equatable {
    public enum Kind: Equatable {
        /// An own block: an outline while planned, filled with what was worked (`session` minus `pauses`).
        case block
        /// Session with no planned block: only its fill.
        case session
        /// Any other Google event: quiet grey, never filled.
        case event
    }
    public var id: String
    public var kind: Kind
    public var title: String
    public var start: Date
    public var end: Date
    public var depth: PlannerDepth
    /// Own items can be moved and resized; foreign events stay read-only.
    public var editable: Bool
    /// Block only: the session started from this block (its fill may run past the outline).
    public var session: DateInterval?
    public var realMinutes: Int
    public var taskID: String?
    /// Origin named with text: «Todoist», «Notion», «Notion Bazar».
    public var source: String?
    public var project: String?
    /// Calendar account of an event («Personal», «Tienda»).
    public var account: String?
    /// The block's task is done.
    public var done: Bool
    /// The block being worked on now (blue outline).
    public var active: Bool
    /// The second line when the caller words it («Notion · 1 h 30»); nil: the default.
    public var subtitle: String?
    /// Of several days or one: something has to be done for it still.
    public var asks = false
    /// Another project's block while the column is filtered (Proyectos): drawn at 35 %, still taking its slot.
    public var dimmed = false
    /// The Google colour chosen for this block or event: kept and editable, never painted («el color es la hora»).
    public var color: NSColor?
    /// A Google event shown from the last read while Google needs reconnecting (Reconectar): dashed grey border.
    public var stale = false
    public enum WriteStatus: String, Equatable {
        case pending = "Guardando en Google"
        case saved = "Guardado en Google"
        case failed = "No se guardó en Google"
        public var mark: String {
            switch self { case .pending: "◷"; case .saved: "✓"; case .failed: "!" }
        }
    }
    public var writeStatus: WriteStatus?
    public var syncLabel: String? { stale ? "Sin actualizar · Solo lectura" : writeStatus?.rawValue }
    /// Block only: the tasks done inside it, in order. The block draws one band per task instead of its text lines.
    public var parts: [PlannerBlockPart] = []
    /// Block only: its one session was finished with ■ (un bloque = una sesión). It never offers ▶ again: its control
    /// is a quiet ✓, and its line says «Terminado · …».
    public var finished = false
    /// A finished block whose session can still go on (its hours have not ended): hovering its ✓ shows ↻
    /// «Reanudar bloque», which reopens that same session.
    public var resumable = false
    /// Block only: the pauses between its session's worked stretches, tinted and named «Pausa · N min».
    public var stretches: [PlannerStretch]?
    public var pauseOwner: String?
    public var pauseName: String?
    public var openBreak = false
    public var pauses: [DateInterval] = []
    /// Block only: the task the block's title names (its `taskID`, kept out of `parts`) is the one in focus while its
    /// session runs. VoiceOver then says «Ahora: «título»», and a one-line box marks it as its active task.
    public var titleTaskActive = false
    /// The meeting to join now, a few minutes before and while it lasts: «Unirse» on its box opens this link.
    public var joinURL: String?
    /// Own planned block a meeting landed on (it came from Google): marked, with «Reajustar» on it. Nothing moves alone.
    public var clash = false
    /// Somebody else is invited, or a room is booked: Google writes to them when its hours change, so nothing pushes it.
    public var guests = false
    /// Own past block nobody did: the free hour «Mover a 17:00» on it takes it to. Nothing moves alone.
    public var moveTo: Date?
    /// Its time was noted by hand («Lo hice»), not measured: said on the block, its help tag and VoiceOver.
    public var manual = false
    /// Running block only: its session is paused («Seguir» instead of «Pausar») and what its big countdown reads.
    public var paused = false
    public var pausedSince: Date?
    public var countdown: PlannerCountdown?

    public init(id: String, kind: Kind, title: String, start: Date, end: Date, depth: PlannerDepth = .deep,
                editable: Bool = false, session: DateInterval? = nil, realMinutes: Int = 0, taskID: String? = nil, source: String? = nil, project: String? = nil,
                account: String? = nil, done: Bool = false, active: Bool = false, subtitle: String? = nil,
                color: NSColor? = nil, stale: Bool = false) {
        self.id = id; self.kind = kind; self.title = title; self.start = start; self.end = end; self.depth = depth
        self.editable = editable; self.session = session; self.realMinutes = realMinutes
        self.taskID = taskID; self.source = source; self.project = project
        self.account = account; self.done = done; self.active = active; self.subtitle = subtitle
        self.color = color; self.stale = stale
    }
}

/// The running block's countdown: towards `end` while it runs (past it, the overtime), or the time `left` while paused.
public enum PlannerCountdown: Equatable {
    case running(until: Date), paused(left: TimeInterval)
    /// «1:17:57», «42:05», «+3:12» once the time is up.
    public func text(at now: Date) -> String {
        let left: TimeInterval = switch self { case let .running(end): end.timeIntervalSince(now); case let .paused(left): left }
        let seconds = Int(abs(left).rounded(left < 0 ? .down : .up)), hours = seconds / 3600
        let tail = String(format: hours > 0 ? "%02d:%02d" : "%d:%02d", seconds / 60 % 60, seconds % 60)
        return (left < 0 && seconds > 0 ? "+" : "") + (hours > 0 ? "\(hours):" : "") + tail
    }
}

/// What moving or stretching a block did to the day: the block itself, the ones it pushed, and the ones that no longer
/// fit before midnight (they go back to the list). One gesture, one «Deshacer».
public struct PlannerRearrangement: Equatable {
    public struct Move: Equatable {
        public var id: String, start: Date, end: Date
        public init(id: String, start: Date, end: Date) { self.id = id; self.start = start; self.end = end }
    }
    public var block: Move, pushed: [Move], overflow: [String]
    public init(block: Move, pushed: [Move] = [], overflow: [String] = []) { self.block = block; self.pushed = pushed; self.overflow = overflow }
}

/// A task inside a block as the block draws it: whether it is done, and whether it is the one Ángel is on now.
public struct PlannerBlockPart: Equatable {
    public var id: String, title: String
    public var done: Bool
    /// The task in focus. The block marks it only while its own session runs.
    public var active: Bool
    public init(id: String, title: String, done: Bool = false, active: Bool = false) {
        self.id = id; self.title = title; self.done = done; self.active = active
    }
}

/// A task's deadline (Todoist `deadline`, not its planned day): a flag under its day's title, «⚑ título · vence · origen».
/// No time and no block; read-only. Amber when the task is at risk, neutral otherwise.
public struct PlannerDeadlineFlag: Equatable {
    /// The task's id (to leave out its «entrega» mark when it is flagged).
    public var id: String
    /// Start of the day it falls on.
    public var day: Date
    public var title: String
    /// Origin named with text: «Todoist».
    public var source: String
    public var atRisk: Bool
    public init(id: String = "", day: Date, title: String, source: String, atRisk: Bool = false) {
        self.id = id; self.day = day; self.title = title; self.source = source; self.atRisk = atRisk
    }
}

public struct PlannerState: Equatable {
    public var mode: PlannerMode
    /// Any moment inside the first visible day (week: any day of the week).
    public var anchor: Date
    public var now: Date
    public var items: [PlannerItem]
    /// Time zone and first weekday used for days and weeks.
    public var calendar: Calendar
    /// Deadlines (entregas) of the visible days: a mark at their hour, never a block.
    public var deadlines: [PlannerDeadline] = []
    /// Todoist deadlines (`deadline`) of the visible days, drawn as flags under the day titles.
    public var deadlineFlags: [PlannerDeadlineFlag] = []
    /// All-day Google events/blocks of the visible days, drawn in a compact strip above the grid when non-empty.
    public var allDay: [PlannerItem] = []
    public init(mode: PlannerMode, anchor: Date, now: Date, items: [PlannerItem] = [], calendar: Calendar = .current) {
        self.mode = mode; self.anchor = anchor; self.now = now; self.items = items
        self.calendar = calendar
    }
}

/// Drag a task from the tasks column onto the calendar: write its id with this type.
public enum PlannerPasteboard {
    public static let task = NSPasteboard.PasteboardType("local.angel.deepwork.task-id")
    public static func item(taskID: String) -> NSPasteboardItem {
        let item = NSPasteboardItem(); item.setString(taskID, forType: task); return item
    }
    public static func taskID(from pasteboard: NSPasteboard) -> String? {
        pasteboard.string(forType: task).flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension PlannerItem {
    /// An own block whose hours passed with nothing measured: «Lo hice», or another hour.
    public func missed(at now: Date) -> Bool { kind == .block && !active && session == nil && end <= now && editable && !done }
    /// The one rule for a block finished early (public so the composition shares it for gap search, drops and their
    /// previews): it keeps its planned outline, but only its worked time is taken. From its session's end (its last
    /// worked minute) to the outline's end the hours are free: a press, drag, drop or double click there makes a new
    /// block, never a task of the finished one, and never moves or resizes it (the worked part still opens its card;
    /// ↻ is the only way back into it). nil: nothing freed (not a block, not finished, running, no session, or the
    /// session reached the outline's end).
    public var freedFrom: Date? {
        guard kind == .block, finished, !active else { return nil }
        // Finished with nothing worked: the whole outline is free again.
        let from = session.map { max(start, $0.end) } ?? start
        return from < end ? from : nil
    }
    /// Where the block stops taking its time: `freedFrom` for a block finished early, its `end` otherwise. Anything
    /// looking for free time (a gap, a drop's new block, a drag's span) should stop at `start` and resume at this.
    public var occupiedEnd: Date { freedFrom ?? end }
}

public struct PlannerStretch: Codable, Hashable, Sendable {
    public var session: String
    public var index: Int
    public var start: Date
    public var end: Date?
    public init(session: String, index: Int, start: Date, end: Date?) {
        self.session = session; self.index = index; self.start = start; self.end = end
    }
}
