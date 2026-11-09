import AppKit

public enum TasksUI {
    /// Pasteboard type of a dragged task row; the string is the task's local id (`TaskItem.id`).
    public static let dragType = NSPasteboard.PasteboardType("local.angel.deepwork.task-id")
}

public enum TaskTab: String, CaseIterable {
    case today, tomorrow, inbox
    public var title: String {
        switch self {
        case .today: "Hoy"
        case .tomorrow: "Mañana"
        case .inbox: "Bandeja"
        }
    }
}

/// Write state of a task as the composition derives it from its confirmed units.
public enum TaskRowState: Hashable {
    /// Not confirmed by the origin yet (also while waiting for a retry).
    case pending
    case failed(String)
    /// Shows «Quedarme con esta» (`onKeepMine`).
    case conflict
    /// «No se puede deshacer: cambió en Todoist».
    case undoRefused
}

/// A day's load: minutes planned against free minutes left in the calendar; `withProposal` when both figures
/// include the AI proposal on screen («· con la propuesta»).
public struct TaskCapacity: Hashable {
    public var committedMinutes: Int
    public var freeMinutes: Int
    public var withProposal: Bool
    public init(committedMinutes: Int, freeMinutes: Int, withProposal: Bool = false) {
        self.committedMinutes = committedMinutes; self.freeMinutes = freeMinutes; self.withProposal = withProposal
    }
}
