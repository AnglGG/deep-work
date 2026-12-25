import Foundation

/// Orders shared by the Mac and the iPhone: the list goes by priority (P1…P3, then without priority; on the same priority by
/// day, hour, and order given), while `byDay` serves the nearest-due suggestion.
public enum TaskOrder {
    public static func byPriority(_ items: [TaskItem], first: (TaskItem) -> Bool = { _ in false }) -> [TaskItem] {
        items.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if level(x) != level(y) { return level(x) < level(y) }
            let (dx, dy) = (x.due?.date ?? "9999", y.due?.date ?? "9999")
            if dx != dy { return dx < dy }
            let (tx, ty) = (x.due?.time ?? "99", y.due?.time ?? "99"), (fx, fy) = (first(x), first(y))
            if tx != ty { return tx < ty }
            return fx != fy ? fx : a.offset < b.offset
        }.map(\.element)
    }
    public static func byDay(_ items: [TaskItem], first: (TaskItem) -> Bool = { _ in false }) -> [TaskItem] {
        items.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element), (dx, dy) = (x.due?.date ?? "9999", y.due?.date ?? "9999")
            if dx != dy { return dx < dy }
            if level(x) != level(y) { return level(x) < level(y) }
            let (tx, ty) = (x.due?.time ?? "99", y.due?.time ?? "99"), (fx, fy) = (first(x), first(y))
            if tx != ty { return tx < ty }
            return fx != fy ? fx : a.offset < b.offset
        }.map(\.element)
    }
    /// 1…3 for P1–P3, 4 for a task without priority.
    public static func level(_ item: TaskItem) -> Int { (1...3).contains(item.priority) ? item.priority : 4 }
}

/// «¿Qué haces a las 13:00?»: the one task put forward, and why, in words.
public struct TaskSuggestion: Equatable {
    public var id: String
    /// «Lo primero, vence hoy».
    public var reason: String

    /// The open task with the nearest day, overdue ones included, up to `within` days ahead; on the same day, the one of
    /// highest priority. nil when nothing has a day that near. `excluding`: the tasks already in a block of today.
    public static func first(in items: [TaskItem], today: Date, calendar: Calendar, excluding: Set<String> = [], within: Int = 7) -> TaskSuggestion? {
        let limit = TaskDates.day(calendar.date(byAdding: .day, value: within, to: today)!, calendar: calendar)
        let open = items.filter { !$0.completed && $0.repeats != TaskRepeat.yearly && !excluding.contains($0.id) && ($0.due.map { $0.date <= limit } ?? false) }
        guard let item = TaskOrder.byDay(open).first, let due = item.due?.date, let days = TaskDates.days(from: today, to: due, calendar: calendar) else { return nil }
        let name = TaskDates.name(due, calendar: calendar, weekday: abs(days) < 7)
        let reason = switch days {
        case -1: "era para ayer"
        case ..<0: "era para el " + name
        case 0: "vence hoy"
        case 1: "vence mañana"
        default: "vence el " + name
        }
        return TaskSuggestion(id: item.id, reason: "Lo primero, " + reason)
    }
}

/// «Que no se te olvide»: a birthday or another yearly reminder, a delivery or a deadline that is near.
public struct TaskMemo: Equatable, Identifiable {
    public var id: String
    public var title: String
    /// Its next day, "yyyy-MM-dd", and the days left (negative: a deadline that has passed).
    public var day: String
    public var daysLeft: Int
    /// It comes back every year: it is never done here.
    public var yearly: Bool
    public init(id: String, title: String, day: String, daysLeft: Int, yearly: Bool = false) {
        self.id = id; self.title = title; self.day = day; self.daysLeft = daysLeft; self.yearly = yearly
    }

    /// `deliveries`: tasks whose own date is a deadline. Yearly reminders show a month ahead, deadlines two weeks.
    public static func upcoming(_ items: [TaskItem], deliveries: Set<String> = [], today: Date, calendar: Calendar, yearly ahead: Int = 30) -> [TaskMemo] {
        items.compactMap { item -> TaskMemo? in
            guard !item.completed else { return nil }
            let yearly = item.repeats == TaskRepeat.yearly
            let day = yearly ? item.due.flatMap { TaskRepeat.next($0.date, from: today, calendar: calendar) }
                : deliveries.contains(item.id) ? item.due?.date
                // A deadline on the task's own day is already said in the list.
                : item.deadline == item.due?.date ? nil : item.deadline
            guard let day, let left = TaskDates.days(from: today, to: day, calendar: calendar), left <= (yearly ? ahead : 14) else { return nil }
            return TaskMemo(id: item.id, title: item.title, day: day, daysLeft: left, yearly: yearly)
        }.sorted { ($0.day, $0.title) < ($1.day, $1.title) }
    }
}

extension TaskRepeat {
    public static func isBirthday(_ title: String) -> Bool { title.range(of: "\\b(cumple|aniversario)", options: [.regularExpression, .caseInsensitive]) != nil }
    /// The next anniversary of `day` from today on; 29 February waits for its leap year, as EventKit repeats it.
    public static func next(_ day: String, from now: Date, calendar: Calendar) -> String? {
        let today = TaskDates.day(now, calendar: calendar), monthDay = String(day.suffix(5)), year = calendar.component(.year, from: now)
        if day >= today { return day }
        return (year...year + 8).lazy.map { String(format: "%04d-", $0) + monthDay }
            .first { $0 >= today && TaskDates.date($0, calendar: calendar) != nil }
    }
}
