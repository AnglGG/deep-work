import Foundation

/// Day view groups. Dated tasks go by their day; someday/waiting are the undated buckets kept in the origin.
/// Completed tasks only stay visible in `today` (checked rows); every other group lists open tasks.
public struct TaskGroups: Equatable {
    public var today: [TaskItem] = []
    public var tomorrow: [TaskItem] = []
    /// Open tasks due after tomorrow.
    public var later: [TaskItem] = []
    public var inbox: [TaskItem] = []
    /// «Atrasadas»: due day before `day`, not completed.
    public var overdue: [TaskItem] = []
    public var someday: [TaskItem] = []
    public var waiting: [TaskItem] = []

    public static func groups(for day: Date, items: [TaskItem], calendar: Calendar = .current) -> TaskGroups {
        let today = TaskDates.day(day, calendar: calendar)
        let tomorrow = TaskDates.day(calendar.date(byAdding: .day, value: 1, to: day)!, calendar: calendar)
        var groups = TaskGroups()
        for item in items {
            guard let due = item.due else {
                if item.completed { continue }
                if item.labels.contains(TaskLabels.someday) { groups.someday.append(item) }
                else if item.labels.contains(TaskLabels.waiting) { groups.waiting.append(item) }
                else { groups.inbox.append(item) }
                continue
            }
            if due.date == today { groups.today.append(item) }
            else if item.completed { continue }
            else if due.date < today { groups.overdue.append(item) }
            else if due.date == tomorrow { groups.tomorrow.append(item) }
            else { groups.later.append(item) }
        }
        return groups
    }
}

enum TaskDates {
    static func day(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func minute(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }

    /// A due moment strictly before `now`; a day without time expires once the day is over.
    static func passed(_ due: TaskDue, now: Date, calendar: Calendar) -> Bool {
        let today = day(now, calendar: calendar)
        if due.date != today { return due.date < today }
        guard let time = due.time else { return false }
        return time < minute(now, calendar: calendar)
    }

    /// Later due day (or same day, later time). Clearing or setting a first date is not a postponement.
    static func isLater(_ new: TaskDue?, than old: TaskDue?) -> Bool {
        guard let new, let old else { return false }
        if new.date != old.date { return new.date > old.date }
        guard let newTime = new.time, let oldTime = old.time else { return false }
        return newTime > oldTime
    }
}
