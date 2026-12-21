import AppKit

/// Visible range of the planner calendar.
public enum PlannerMode: CaseIterable, Equatable {
    case day, threeDays, week
    public var days: Int { switch self { case .day: 1; case .threeDays: 3; case .week: 7 } }
    public var title: String { switch self { case .day: "Día"; case .threeDays: "3 días"; case .week: "Semana" } }
}

/// Kind of work, as declared when planning or starting a session.
public enum PlannerDepth: Equatable { case deep, shallow }

/// One app used inside a block or session, as «Lo hecho» names it («TikTok · 12 min»).
public struct PlannerApp: Equatable {
    public var name: String, minutes: Int
    /// iPhone use; otherwise the Mac.
    public var iPhone: Bool
    /// A distraction app inside a deep block: drawn in the warning colour.
    public var distraction: Bool
    /// When this app was used inside its stretch (the activity strip's apps), to note the time lost on it alone.
    public var spans: [DateInterval]
    public init(name: String, minutes: Int, iPhone: Bool = false, distraction: Bool = false, spans: [DateInterval] = []) {
        self.name = name; self.minutes = minutes; self.iPhone = iPhone; self.distraction = distraction; self.spans = spans
    }
}

/// One use of a distraction app inside deep work, at its own hours: «Instagram · 17:42 – 17:44 · 1 min 24 s».
public struct PlannerUse: Equatable {
    public var name: String
    public var start: Date, end: Date
    public var iPhone: Bool
    public init(name: String, start: Date, end: Date, iPhone: Bool = false) {
        self.name = name; self.start = start; self.end = end; self.iPhone = iPhone
    }
    public var seconds: Int { max(0, Int(end.timeIntervalSince(start).rounded())) }
}

/// Past time noted from the planner: work done (a registered session) or time lost on an app.
public enum PlannerLog: Equatable { case work, waste }

/// One stretch of real use on the activity strip, with its apps most used first. The strip has two lanes on one time
/// axis: the Mac's and, beside it, the iPhone's; each device keeps all its own time, so where both were used both show.
public struct PlannerActivity: Equatable {
    public var start: Date
    public var end: Date
    public var apps: [PlannerApp]
    /// When the distraction happened, painted at its hours inside the stretch.
    public var distraction: [DateInterval]
    /// The iPhone's lane; otherwise the Mac's.
    public var iPhone: Bool
    /// Minutes really used, rounded once from the apps' seconds (nil: the sum of the apps' minutes).
    var used: Int?
    public init(start: Date, end: Date, apps: [PlannerApp], distraction: [DateInterval] = [], iPhone: Bool = false, usedMinutes: Int? = nil) {
        self.start = start; self.end = end; self.apps = apps; self.distraction = distraction; self.iPhone = iPhone; used = usedMinutes
    }
    public var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
    /// Minutes really used: the apps' own time, without the short pauses a stretch joins.
    public var usedMinutes: Int { used ?? apps.reduce(0) { $0 + $1.minutes } }
    public var distractionMinutes: Int { apps.filter(\.distraction).reduce(0) { $0 + $1.minutes } }
}

/// One thing drawn on the calendar. Times are absolute; minutes come already attributed by the caller
/// (real = session minus iPhone), the view never derives them from the geometry.
public struct PlannerItem: Equatable {
    public enum Kind: Equatable {
        /// Planned task block (outline). `session` and `iPhone` paint what really happened inside it.
        case block
        /// Session with no planned block: fill without outline, «título · minutos».
        case session
        /// Google event: grey outline, never filled.
        case event
        /// Local routine with its round check.
        case routine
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
    /// iPhone use attributed to this item: left out of its fill (the iPhone's own lane on the strip shows it).
    public var iPhone: [DateInterval]
    public var realMinutes: Int
    public var iPhoneMinutes: Int
    public var taskID: String?
    /// Origin named with text: «Todoist», «Notion», «Notion Budgy».
    public var source: String?
    public var project: String?
    /// Calendar account of an event («Personal», «CutMax»).
    public var account: String?
    /// A done routine or block (the block's task is done): routines get their fill, blocks a quiet title.
    public var done: Bool
    public var streak: Int?
    /// The block being worked on now (blue outline).
    public var active: Bool
    /// The second line when the caller words it («Notion · 1 h 30»); nil: the default.
    public var subtitle: String?
    /// Another project's block while the column is filtered (Proyectos): drawn at 35 %, still taking its slot.
    public var dimmed = false
    /// The Google colour chosen for this block or event: only its border takes it (BloqueEditor).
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
    /// What was used inside it, longest first (Mac and iPhone): the third line, the help tag and the card.
    public var apps: [PlannerApp] = []
    /// Distraction inside a deep block or session: highlighted over the fill.
    public var distraction: [DateInterval] = []
    /// «25 de 60 min en TikTok/Instagram» when there was distraction.
    public var distractionSummary: String?
    /// Each distraction use behind `distraction`, by start: «N distracciones en foco · X ›» on the card, listed in its popover.
    public var distractionUses: [PlannerUse] = []
    /// Block only: the tasks done inside it, in order. The block draws one band per task instead of its text lines.
    public var parts: [PlannerBlockPart] = []
    /// Block only: its one session was finished with ■ (un bloque = una sesión). It never offers ▶ again: its control
    /// is a quiet ✓, and its line says «Terminado · …».
    public var finished = false
    /// A finished block whose session can still go on (its hours have not ended): hovering its ✓ shows ↻
    /// «Reanudar bloque», which reopens that same session.
    public var resumable = false
    /// Block only: the pauses between its session's worked stretches, left unfilled and named «Pausa · N min».
    public var pauses: [DateInterval] = []
    /// Block only: the task the block's title names (its `taskID`, kept out of `parts`) is the one in focus while its
    /// session runs. VoiceOver then says «Ahora: «título»», and a one-line box marks it as its active task.
    public var titleTaskActive = false

    public init(id: String, kind: Kind, title: String, start: Date, end: Date, depth: PlannerDepth = .deep,
                editable: Bool = false, session: DateInterval? = nil, iPhone: [DateInterval] = [], realMinutes: Int = 0,
                iPhoneMinutes: Int = 0, taskID: String? = nil, source: String? = nil, project: String? = nil,
                account: String? = nil, done: Bool = false, streak: Int? = nil, active: Bool = false, subtitle: String? = nil,
                color: NSColor? = nil, stale: Bool = false) {
        self.id = id; self.kind = kind; self.title = title; self.start = start; self.end = end; self.depth = depth
        self.editable = editable; self.session = session; self.iPhone = iPhone; self.realMinutes = realMinutes
        self.iPhoneMinutes = iPhoneMinutes; self.taskID = taskID; self.source = source; self.project = project
        self.account = account; self.done = done; self.streak = streak; self.active = active; self.subtitle = subtitle
        self.color = color; self.stale = stale
    }
}

/// A task inside a block as the block draws it: a band with its planned attention, the real time worked on it in the
/// block, the part of that time lost to distraction, and whether it is done or the one Ángel is on now.
public struct PlannerBlockPart: Equatable {
    public var id: String, title: String
    public var done: Bool
    /// The task in focus. The block marks it only while its own session runs.
    public var active: Bool
    public init(id: String, title: String, done: Bool = false, active: Bool = false) {
        self.id = id; self.title = title; self.done = done; self.active = active
    }
}

/// Tasks that are due and have no free slot left today.
public struct PlannerRisk: Equatable {
    public var tasks: [String]
    public init(tasks: [String]) { self.tasks = tasks }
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

/// Figures of the «Semana · Repaso» panel; the Week/Month selector only swaps which set is shown.
public struct PlannerReview: Equatable {
    public struct Project: Equatable {
        public var name: String, source: String?, minutes: Int
        public var logo: NSImage?
        public init(name: String, source: String? = nil, minutes: Int, logo: NSImage? = nil) {
            self.name = name; self.source = source; self.minutes = minutes; self.logo = logo
        }
    }
    /// One project's row of the week strip: per day, Ángel's sessions as fractions of the day's working hours (0…1).
    public struct Strip: Equatable {
        public var name: String
        public var logo: NSImage?
        public var you: [[ClosedRange<Double>]]
        public init(name: String, logo: NSImage? = nil, you: [[ClosedRange<Double>]]) {
            self.name = name; self.logo = logo; self.you = you
        }
    }
    public struct Figures: Equatable {
        public var deepPlanned: Int, deepReal: Int, tasksDone: Int, iPhone: Int, routinesDone: Int, routinesTotal: Int
        public var projects: [Project]
        /// «Tu tiempo»: every session.
        public var you: Int
        /// The week strip, by project; `days` names its columns («L», «M»…). Empty: no strip.
        public var strip: [Strip], days: [String]
        public init(deepPlanned: Int, deepReal: Int, tasksDone: Int, iPhone: Int, routinesDone: Int, routinesTotal: Int,
                    projects: [Project], you: Int = 0,
                    strip: [Strip] = [], days: [String] = []) {
            self.deepPlanned = deepPlanned; self.deepReal = deepReal; self.tasksDone = tasksDone; self.iPhone = iPhone
            self.routinesDone = routinesDone; self.routinesTotal = routinesTotal; self.projects = projects
            self.you = you; self.strip = strip; self.days = days
        }
    }
    public var week: Figures, month: Figures
    public init(week: Figures, month: Figures) {
        self.week = week; self.month = month
    }
}

public struct PlannerState: Equatable {
    public var mode: PlannerMode
    /// Any moment inside the first visible day (week: any day of the week).
    public var anchor: Date
    public var now: Date
    public var items: [PlannerItem]
    public var risk: PlannerRisk?
    public var review: PlannerReview?
    /// Time zone and first weekday used for days and weeks.
    public var calendar: Calendar
    /// Planned minutes shown beside a day's title («Mañana · dom 9  4 h 10»), by start of day.
    public var dayLoads: [Date: Int] = [:]
    /// What was really used, app by app: the day's «iPhone · total ▾» detail, and the strip beside the blocks when shown.
    public var activity: [PlannerActivity] = []
    /// The usage strip (Mac and iPhone lanes) beside the blocks; off by default, switched from the day's usage detail.
    public var showsUsageStrip = false
    /// «Hoy» instead of «Hoy · sáb 8» (the narrow calendar of «Cerrar el día»).
    public var shortDayTitles = false
    /// Deadlines (entregas) of the visible days: a mark at their hour, never a block.
    public var deadlines: [PlannerDeadline] = []
    /// «Repaso del día» beside Día and 3 días; nil: no review to show.
    public var dayReview: PlannerDayReview?
    /// Todoist deadlines (`deadline`) of the visible days, drawn as flags under the day titles.
    public var deadlineFlags: [PlannerDeadlineFlag] = []
    /// All-day Google events/blocks of the visible days, drawn in a compact strip above the grid when non-empty.
    public var allDay: [PlannerItem] = []
    public init(mode: PlannerMode, anchor: Date, now: Date, items: [PlannerItem] = [], risk: PlannerRisk? = nil,
                review: PlannerReview? = nil, calendar: Calendar = .current) {
        self.mode = mode; self.anchor = anchor; self.now = now; self.items = items; self.risk = risk; self.review = review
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
