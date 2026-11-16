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
    /// iPhone use (hatched); otherwise the Mac.
    public var iPhone: Bool
    /// A distraction app inside a deep block: drawn in the warning colour.
    public var distraction: Bool
    /// When this app was used inside its stretch (the activity strip's apps), to note the time lost on it alone.
    public var spans: [DateInterval]
    public init(name: String, minutes: Int, iPhone: Bool = false, distraction: Bool = false, spans: [DateInterval] = []) {
        self.name = name; self.minutes = minutes; self.iPhone = iPhone; self.distraction = distraction; self.spans = spans
    }
}

/// Past time noted from the planner: work done (a registered session) or time lost on an app.
public enum PlannerLog: Equatable { case work, waste }

/// One stretch of real use (Mac and iPhone) on the activity strip, with its apps most used first.
public struct PlannerActivity: Equatable {
    public var start: Date
    public var end: Date
    public var apps: [PlannerApp]
    /// When the distraction happened, painted at its hours inside the stretch.
    public var distraction: [DateInterval]
    public init(start: Date, end: Date, apps: [PlannerApp], distraction: [DateInterval] = []) {
        self.start = start; self.end = end; self.apps = apps; self.distraction = distraction
    }
    public var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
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
        /// Change proposed by the AI: dashed outline.
        case proposal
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
    /// iPhone use attributed to this item (hatching).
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
    /// The second line when the caller words it («Notion · 1 h 30», «Propuesta · Budgy»); nil: the default.
    public var subtitle: String?
    /// Another project's block while the column is filtered (Proyectos): drawn at 35 %, still taking its slot.
    public var dimmed = false
    /// The Google colour chosen for this block or event: only its border takes it (BloqueEditor).
    public var color: NSColor?
    /// A Google event shown from the last read while Google needs reconnecting (Reconectar): dashed grey border.
    public var stale = false
    /// What was used inside it, longest first (Mac and iPhone): the third line, the help tag and the card.
    public var apps: [PlannerApp] = []
    /// Distraction inside a deep block or session: highlighted over the fill and the hatching.
    public var distraction: [DateInterval] = []
    /// «25 de 60 min en TikTok/Instagram» when there was distraction.
    public var distractionSummary: String?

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

/// A T3 thread on the day's agents lane: what happened (its turns) and how long it waited for Ángel's reply. A record
/// read from T3, never a plan.
public struct PlannerAgent: Equatable {
    public var id: String
    public var title: String
    /// Deep Work project («Budgy»); nil: «Sin proyecto».
    public var project: String?
    /// Each agent turn (a running one ends now).
    public var turns: [DateInterval]
    /// From the end of a turn to Ángel's next message in the thread.
    public var waits: [DateInterval]
    public init(id: String, title: String, project: String? = nil, turns: [DateInterval], waits: [DateInterval] = []) {
        self.id = id; self.title = title; self.project = project; self.turns = turns; self.waits = waits
    }
    public var start: Date { (turns.map(\.start) + waits.map(\.start)).min() ?? .distantPast }
    public var end: Date { (turns.map(\.end) + waits.map(\.end)).max() ?? .distantPast }
    public var minutes: Int { Int((turns.reduce(0) { $0 + $1.duration } / 60).rounded()) }
    public var waitedMinutes: Int { Int((waits.reduce(0) { $0 + $1.duration } / 60).rounded()) }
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
        /// Agent turns of the project's T3 threads (they may overlap; never part of `minutes`).
        public var agentMinutes: Int
        /// «Varios proyectos»: sessions during which Ángel wrote in threads of another project.
        public var mixed: Bool
        public var logo: NSImage?
        public init(name: String, source: String? = nil, minutes: Int, agentMinutes: Int = 0, mixed: Bool = false, logo: NSImage? = nil) {
            self.name = name; self.source = source; self.minutes = minutes; self.agentMinutes = agentMinutes; self.mixed = mixed; self.logo = logo
        }
    }
    /// One project's row of the week strip: per day, Ángel's sessions and the agents' turns as fractions of the day's
    /// working hours (0…1).
    public struct Strip: Equatable {
        public var name: String
        public var logo: NSImage?
        public var you: [[ClosedRange<Double>]], agents: [[ClosedRange<Double>]]
        public init(name: String, logo: NSImage? = nil, you: [[ClosedRange<Double>]], agents: [[ClosedRange<Double>]]) {
            self.name = name; self.logo = logo; self.you = you; self.agents = agents
        }
    }
    public struct Figures: Equatable {
        public var deepPlanned: Int, deepReal: Int, tasksDone: Int, iPhone: Int, routinesDone: Int, routinesTotal: Int
        public var projects: [Project]
        /// «Tu tiempo»: every session; «agentes trabajando»: every T3 turn. They are never added together.
        public var you: Int, agents: Int
        /// From the end of a turn to Ángel's next message in that thread, and when most of it happened.
        public var waited: Int, waitNote: String?
        /// The week strip, by project; `days` names its columns («L», «M»…). Empty: no strip.
        public var strip: [Strip], days: [String]
        public init(deepPlanned: Int, deepReal: Int, tasksDone: Int, iPhone: Int, routinesDone: Int, routinesTotal: Int,
                    projects: [Project], you: Int = 0, agents: Int = 0, waited: Int = 0, waitNote: String? = nil,
                    strip: [Strip] = [], days: [String] = []) {
            self.deepPlanned = deepPlanned; self.deepReal = deepReal; self.tasksDone = tasksDone; self.iPhone = iPhone
            self.routinesDone = routinesDone; self.routinesTotal = routinesTotal; self.projects = projects
            self.you = you; self.agents = agents; self.waited = waited; self.waitNote = waitNote; self.strip = strip; self.days = days
        }
    }
    public var week: Figures, month: Figures
    /// AI comment on the period; nil until the AI has written one.
    public var comment: String?
    /// Suggested questions: each opens the AI panel with it. Free questions go to ⌘K.
    public var questions: [String]
    public static let suggested = ["¿Qué agentes esperaron más y por qué?", "¿Cuántos a la vez me funcionan mejor?", "Compara con la semana pasada"]
    public init(week: Figures, month: Figures, comment: String? = nil, questions: [String] = PlannerReview.suggested) {
        self.week = week; self.month = month; self.comment = comment; self.questions = questions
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
    /// What was really used, app by app: the day view draws it as a strip beside the blocks.
    public var activity: [PlannerActivity] = []
    /// T3 threads with agent turns: the day view draws them in a lane beside Ángel's blocks.
    public var agents: [PlannerAgent] = []
    /// «Hoy» instead of «Hoy · sáb 8» (the narrow calendar of «Cerrar el día»).
    public var shortDayTitles = false
    /// Deadlines (entregas) of the visible days: a mark at their hour, never a block.
    public var deadlines: [PlannerDeadline] = []
    /// «Repaso del día» beside Día and 3 días; nil: no review to show.
    public var dayReview: PlannerDayReview?
    /// Todoist deadlines (`deadline`) of the visible days, drawn as flags under the day titles.
    public var deadlineFlags: [PlannerDeadlineFlag] = []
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
