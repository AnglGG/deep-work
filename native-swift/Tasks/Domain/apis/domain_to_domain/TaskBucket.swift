import Foundation

/// Where a task stands (GTD): what he is on, what can be done now, and the three ways of being for later.
public enum TaskBucket: String, Codable, CaseIterable, Sendable {
    case next, doing, waiting, dated, someday
    public static let later: [TaskBucket] = [.waiting, .dated, .someday]
}

/// Where he put a task by hand. Its origin keeps what it can (Todoist's labels, a Notion status, the date); this is for the rest.
public struct TaskPlacement: Codable, Equatable {
    /// `later`: as its origin says, whatever was worked on it before.
    public enum Kind: String, Codable { case doing, next, later, waiting, someday }
    public var kind: Kind
    public var at: Date
    public init(_ kind: Kind, at: Date) { self.kind = kind; self.at = at }
}

extension TaskBucket {
    /// `today`: "yyyy-MM-dd". `started`: worked on, or so in its board, since it was last put anywhere.
    /// A future date keeps a task for that day, unless he put it among the next ones: then it is when it is due.
    /// `plan`: the first day of what it is for («Bilbao», in the calendar). With no day of its own, it has that one.
    public static func of(_ item: TaskItem, placed: TaskPlacement.Kind? = nil, started: Bool = false, plan: String? = nil, today: String) -> TaskBucket {
        let ahead = (item.due?.date ?? plan).map { $0 > today } ?? false
        // One that repeats is done until its next day.
        if ahead, item.repeats != nil { return .dated }
        if started { return .doing }
        switch placed {
        case .doing: return .doing
        case .next: return .next
        case .waiting: return .waiting
        case .someday: return .someday
        case .later, nil: break
        }
        if item.due == nil && plan == nil || ahead {
            if item.labels.contains(TaskLabels.waiting) { return .waiting }
            if item.labels.contains(TaskLabels.someday), !ahead { return .someday }
        }
        return ahead ? .dated : .next
    }
    /// «En curso», as boards call it.
    public static func isStarted(status: String?) -> Bool {
        guard let status else { return false }
        return ["en curso", "en progreso", "in progress", "doing", "haciendo"].contains(
            status.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces))
    }
}
