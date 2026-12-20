import AppKit

/// A deadline (entrega) as the calendar marks it: a line at its hour with its title. `risk`: the free time left
/// before it no longer covers what it needs.
public struct PlannerDeadline: Equatable {
    public var id: String, title: String, at: Date, risk: Bool
    public init(id: String, title: String, at: Date, risk: Bool = false) { self.id = id; self.title = title; self.at = at; self.risk = risk }
}

/// «Repaso del día» (Sunsama-like): first the overdue tasks, one decision each; then the deadlines that no longer
/// fit; then the day's load while tasks are dragged onto the calendar. Values come worded by the caller.
public struct PlannerDayReview: Equatable {
    public struct Overdue: Equatable {
        public var id: String, title: String
        /// «Universidad · hace 3 días».
        public var meta: String
        public init(id: String, title: String, meta: String) { self.id = id; self.title = title; self.meta = meta }
    }
    public struct Deadline: Equatable {
        public var id: String, title: String
        /// «lun 23 · 23:59».
        public var when: String
        /// «Necesita 4 h y quedan 3 h libres» or «Sin estimación: ¿cuánto necesita?».
        public var note: String
        public var risk: Bool
        /// No estimate yet: the row offers «Estimar ▾» (without it there is nothing to compare).
        public var slots: [DateInterval]
        public var distribution: String?
        public var needsEstimate: Bool
        public init(id: String, title: String, when: String, note: String, risk: Bool, needsEstimate: Bool = false, slots: [DateInterval] = [], distribution: String? = nil) {
            self.slots = slots; self.distribution = distribution
            self.id = id; self.title = title; self.when = when; self.note = note; self.risk = risk; self.needsEstimate = needsEstimate
        }
    }
    public var overdue: [Overdue]
    public var deadlines: [Deadline]
    /// «3 h 20 planificadas · 6 h libres».
    public var load: String
    /// «Te pasas 1 h 10»: the day no longer fits.
    public var over: String?
    public init(overdue: [Overdue] = [], deadlines: [Deadline] = [], load: String = "", over: String? = nil) {
        self.overdue = overdue; self.deadlines = deadlines; self.load = load; self.over = over
    }
}

/// What to do with an overdue task in the review.
public enum PlannerOverdueAction: Equatable { case today, tomorrow, nextWeek, inbox, delete }

/// A task inside a block worked on in parallel (with AI agents): no per-task time budget — the block owns the time
/// window, and its tasks are a live checklist with optional factual real time worked.
public struct PlannerBlockTask: Equatable {
    public enum Outcome: String, Equatable, CaseIterable { case complete, partial, missed
        public var title: String { switch self { case .complete: "Completado"; case .partial: "Parcial"; case .missed: "No hecho" } }
    }
    public var id: String, title: String
    /// Optional legacy attention note (empty in AI-native time-free blocks).
    public var attention: String
    public var completionTitle = "Completar"
    public var outcome: Outcome?
    /// Completed in its origin or closed as «Completado».
    public var done: Bool
    /// The task Ángel is on now (the active task of the running block).
    public var active: Bool
    /// Real time worked on it in this block, «25 min»; nil before any.
    public var real: String?
    public init(id: String, title: String, attention: String = "", outcome: Outcome? = nil, done: Bool = false, active: Bool = false, real: String? = nil) {
        self.id = id; self.title = title; self.attention = attention; self.outcome = outcome
        self.done = done || outcome == .complete; self.active = active; self.real = real
    }
    /// The right-hand text of its row: «ahora · 25 min» while active, else factual real time (plus attention only when set).
    public var trailing: String {
        if active { return "ahora · " + (real ?? "0 min") }
        return [real, attention.isEmpty ? nil : attention].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The duration asked when a task is dropped on the calendar (a new block) or on a block (attention inside it).
public struct PlannerDurationAsk: Equatable {
    /// «Duración» or «Atención en «Trabajo con IA»».
    public var title: String
    public var task: String
    public var minutes: Int
    /// «Tu estimación + 25 %».
    public var note: String
    public var confirm: String
    public init(title: String, task: String, minutes: Int, note: String, confirm: String = "Crear") {
        self.title = title; self.task = task; self.minutes = minutes; self.note = note; self.confirm = confirm
    }
    /// The chips: the proposed minutes and the usual lengths around it, shortest first.
    public var choices: [Int] { Array(Set([minutes, 30, 45, 60, 90, 120])).sorted() }
}
