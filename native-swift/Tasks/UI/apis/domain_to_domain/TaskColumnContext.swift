import Foundation

/// What the composition knows beyond the tasks: the block being worked on, those that hold tasks and the day's list.
public struct TaskColumnContext: Equatable {
    /// The task of the block in progress.
    public var activeID: String?
    /// The pending tasks of the block in progress, in its order: «En curso» on top of the list.
    public var running: [String] = []
    /// The session of the block in progress is paused.
    public var paused = false
    /// Where he put tasks by hand, and those started since (worked on, or so in their board): `TaskBucket.of`.
    public var placed: [String: TaskPlacement.Kind] = [:], started: Set<String> = []
    /// Minutes worked on each task that is not the one in progress.
    public var worked: [String: Int] = [:]
    /// Tasks waiting in a block that has not ended: they leave the list until then.
    public var planned: Set<String> = []
    /// Own blocks not ended yet (today and tomorrow), in time order: «Añadir a un bloque ▸» on a row.
    public var blocks: [TaskBlockOption] = []
    /// What is ahead in the calendar and what has to be done for each: «Más tarde» is grouped by them.
    public var plans: [TaskPlan] = []
    /// «Que no se te olvide», at the end of the list (`TaskMemo.upcoming`).
    public var memos: [TaskMemo] = []
    /// Where the «done» of each of them is, asked for and not answered yet or refused; none: it is open.
    public var memoStates: [String: TaskMemoState] = [:]
    /// The day's list from outside (Gestor): its parked tasks join the list and those not loaded show dimmed.
    public var today: TaskToday?
    /// A block's session is open: a row's ▶ makes that task the block's active one («Cambiar a esta tarea») instead of
    /// starting another session.
    public var switching: Bool
    public init(activeID: String? = nil, today: TaskToday? = nil, switching: Bool = false) {
        self.activeID = activeID; self.today = today; self.switching = switching
    }

    /// Where an open task of his stands, here and on the iPhone.
    public func bucket(of item: TaskItem, today key: String) -> TaskBucket {
        if activeID == item.id || running.contains(item.id) { return .doing }
        let bucket = TaskBucket.of(item, placed: placed[item.id], started: started.contains(item.id), plan: plan(of: item.id)?.day, today: key)
        // Gestor's list for the day brings its parked tasks back.
        return [.waiting, .someday].contains(bucket) && today?.order.contains(item.id) == true ? .next : bucket
    }
    public func plan(of id: String) -> TaskPlan? { plans.first { $0.tasks.contains(id) } }
    /// What there is to do today, in the list's order, for the notch: without the tasks of later days nor the parked ones.
    public func agenda(_ items: [TaskItem], today: Date, calendar: Calendar, first: (TaskItem) -> Bool) -> [TaskItem] {
        let key = TaskText.dayKey(today, calendar)
        return TaskListing(items: items, today: today, calendar: calendar, context: self, parkedOpen: false, first: first).sections
            .flatMap { section in section.items.filter { section.kind != .pending || $0.due.map { $0.date <= key } ?? true } }
    }
}

public enum TaskMemoState: Equatable {
    case saving
    /// Its origin does not answer: it goes by itself when it does.
    case waiting
    case refused(String)
}

/// The tasks Gestor chose for today, read-only for the column.
public struct TaskToday: Equatable {
    public var carriedFrom: String?
    /// Task ids in priority order: loaded tasks' ids and the placeholders' ids.
    public var order: [String]
    /// Tasks of the list that are not loaded: drawn dimmed with their title, never dragged, completed or edited.
    public var missing: [TaskItem]
    public init(order: [String] = [], missing: [TaskItem] = []) {
        self.order = order; self.missing = missing
    }
}

/// A block a task can join from its row's menu: «Hoy 16:00 · Escribir memoria».
public struct TaskBlockOption: Equatable {
    public var id: String
    public var label: String
    public init(id: String, label: String) { self.id = id; self.label = label }
}

/// Something of the calendar that takes days («Bilbao», «jueves 7»), with the tasks that are for it.
public struct TaskPlan: Equatable {
    public var id: String, title: String, when: String
    /// Its first day, "yyyy-MM-dd".
    public var day: String
    public var tasks: [String]
    public init(id: String, title: String, when: String, day: String, tasks: [String]) { self.id = id; self.title = title; self.when = when; self.day = day; self.tasks = tasks }
}

/// A work block being composed in the column («¿Qué haces a las 13:00?»): multiple tasks checked, custom duration,
/// and an explicit «Poner» / «Empezar» button.
public struct TaskBlockComposition: Equatable {
    public var start: Date
    public var end: Date
    /// Maximum allowed end (next block/meeting or end of day); duration pills exceeding this are disabled.
    public var limit: Date
    /// Selected task IDs in selection order.
    public var tasks: [String]
    /// True when composing a block starting right now («Empezar» instead of «Poner»).
    public var starts: Bool

    public init(start: Date, end: Date, limit: Date, tasks: [String] = [], starts: Bool = false) {
        self.start = start; self.end = end; self.limit = limit; self.tasks = tasks; self.starts = starts
    }
    public var minutes: Int { max(15, Int(round(end.timeIntervalSince(start) / 60))) }
    public var maxMinutes: Int { max(15, Int(round(limit.timeIntervalSince(start) / 60))) }
}
