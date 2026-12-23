import AppKit

/// A deadline (entrega) as the calendar marks it: a line at its hour with its title.
public struct PlannerDeadline: Equatable {
    public var id: String, title: String, at: Date
    public init(id: String, title: String, at: Date) { self.id = id; self.title = title; self.at = at }
}

/// A task of a block's checklist.
public struct PlannerBlockTask: Equatable {
    public enum Outcome: String, Equatable, CaseIterable { case complete, partial, missed
        public var title: String { switch self { case .complete: "Completado"; case .partial: "Parcial"; case .missed: "No hecho" } }
    }
    public var id: String, title: String
    /// «Todoist · Universidad»: its origin and project, worded by the caller. The card shows it, muted, under the
    /// title only when another row of the block has the same title, so the two can be told apart.
    public var subtitle: String?
    public var completionTitle = "Completar"
    public var outcome: Outcome?
    /// The task Ángel is on now (the last one dropped on the block in progress).
    public var active: Bool
    public init(id: String, title: String, subtitle: String? = nil, outcome: Outcome? = nil, active: Bool = false) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.outcome = outcome; self.active = active
    }
    /// The right-hand text of its row: «ahora» while active.
    public var trailing: String { active ? "ahora" : "" }
}
