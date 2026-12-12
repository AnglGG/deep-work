import Foundation
import TasksDomain

func groupChecks(_ checks: Checks) throws {
    func task(_ id: String, _ date: String?, labels: [String] = [], completed: Bool = false) -> TaskItem {
        TaskItem(id: id, origin: .todoist, originID: id, title: id, labels: labels, due: date.map { TaskDue(date: $0) },
                 completed: completed, version: "1")
    }
    var future = task("later", "2026-11-10")
    let items = [task("late", "2026-11-05"), task("late-done", "2026-11-05", completed: true), task("today", "2026-11-08"),
                 task("today-done", "2026-11-08", completed: true), task("tomorrow", "2026-11-09"),
                 future,
                 task("inbox", nil), task("someday", nil, labels: [TaskLabels.someday]), task("waiting", nil, labels: [TaskLabels.waiting]),
                 task("inbox-done", nil, completed: true)]
    let day = Harness.date("2026-11-08T10:00:00Z")
    let groups = TaskGroups.groups(for: day, items: items, calendar: Harness.calendar)
    try checks.check("Task from 3 days ago without closing the day is overdue", groups.overdue.map(\.id) == ["late"])
    try checks.check("Today keeps its completed rows; tomorrow is separate", groups.today.map(\.id) == ["today", "today-done"] && groups.tomorrow.map(\.id) == ["tomorrow"])
    try checks.check("Future tasks after tomorrow stay visible until completed", groups.later.map(\.id) == ["later"])
    future.completed = true
    let completed = TaskGroups.groups(for: day, items: [future], calendar: Harness.calendar)
    try checks.check("Completing the same future task removes it from later", completed.later.isEmpty)
    try checks.check("Inbox has undated open tasks outside someday and waiting", groups.inbox.map(\.id) == ["inbox"])
    try checks.check("Someday and waiting come from origin labels", groups.someday.map(\.id) == ["someday"] && groups.waiting.map(\.id) == ["waiting"])
}
