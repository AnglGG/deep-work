import Foundation
import TasksDomain

func orderChecks(_ checks: Checks) throws {
    func task(_ id: String, _ date: String? = nil, _ time: String? = nil, priority: Int = 4, done: Bool = false, deadline: String? = nil, repeats: String? = nil) -> TaskItem {
        var item = TaskItem(id: id, origin: .todoist, originID: id, title: id, priority: priority, due: date.map { TaskDue(date: $0, time: time) }, completed: done, version: "1")
        item.deadline = deadline; item.repeats = repeats
        return item
    }
    // Sunday 8 November 2026.
    let day = Harness.date("2026-11-08T10:00:00Z"), calendar = Harness.calendar
    let mixed = [task("none1", priority: 1), task("next", "2026-11-10"), task("today9", "2026-11-08", "09:00"), task("late", "2026-11-05"),
                 task("todayP2", "2026-11-08", priority: 2), task("none"), task("today8", "2026-11-08", "08:00")]
    try checks.check("By day, overdue first and undated last; same day by priority, then hour",
        TaskOrder.byDay(mixed).map(\.id) == ["late", "todayP2", "today8", "today9", "next", "none1", "none"])
    try checks.check("By priority, P1…P3 then without priority; same priority by day, then hour",
        TaskOrder.byPriority(mixed).map(\.id) == ["none1", "todayP2", "late", "today8", "today9", "next", "none"])

    func labelled(_ label: String, _ date: String? = nil) -> TaskItem { var item = task("l", date); item.labels = [label]; return item }
    func stands(_ item: TaskItem, _ placed: TaskPlacement.Kind? = nil, started: Bool = false) -> TaskBucket { TaskBucket.of(item, placed: placed, started: started, today: "2026-11-08") }
    try checks.check("Where a task stands: its day, its list, or where he put it",
        [stands(task("a")), stands(task("a", "2026-11-05")), stands(task("a", "2026-11-08")), stands(task("a", "2026-11-10"))] == [.next, .next, .next, .dated]
        && [stands(labelled(TaskLabels.waiting)), stands(labelled(TaskLabels.waiting, "2026-11-10")), stands(labelled(TaskLabels.waiting, "2026-11-08")), stands(labelled(TaskLabels.someday))] == [.waiting, .waiting, .next, .someday]
        && [stands(task("a", "2026-11-10"), .next), stands(task("a"), .doing), stands(task("a", "2026-11-10"), started: true), stands(task("a"), .waiting), stands(task("a", "2026-11-10"), .later)] == [.next, .doing, .doing, .waiting, .dated])
    try checks.check("One that repeats is done until its next day, whatever was worked on it", stands(task("a", "2026-11-10", repeats: "every day"), .doing, started: true) == .dated
        && stands(task("a", "2026-11-08", repeats: "every day"), started: true) == .doing && TaskBucket.isStarted(status: "En Curso") && !TaskBucket.isStarted(status: "Por hacer") && !TaskBucket.isStarted(status: nil))

    func suggestion(_ items: [TaskItem], _ out: Set<String> = []) -> String? {
        TaskSuggestion.first(in: items, today: day, calendar: calendar, excluding: out).map { $0.id + ": " + $0.reason }
    }
    let reasons = [("2026-10-04", "era para el 4 de octubre"), ("2026-11-06", "era para el viernes"), ("2026-11-07", "era para ayer"), ("2026-11-08", "vence hoy"),
                   ("2026-11-09", "vence mañana"), ("2026-11-12", "vence el jueves"), ("2026-11-15", "vence el 15 de noviembre")]
    try checks.check("The suggestion says why in words", reasons.allSatisfy { suggestion([task("a", $0.0)]) == "a: Lo primero, " + $0.1 })
    try checks.check("One suggestion: nearest day, then priority; never one already in a block, done, undated or beyond a week",
        suggestion(mixed) == "late: Lo primero, era para el jueves" && suggestion(mixed, ["late"]) == "todayP2: Lo primero, vence hoy"
        && suggestion([task("far", "2026-11-16"), task("none"), task("done", "2026-11-08", done: true), task("cumple", "2026-11-08", repeats: TaskRepeat.yearly)]) == nil)

    let memos = TaskMemo.upcoming([
        task("cumple", "2025-11-11", repeats: TaskRepeat.yearly), task("far", "2025-12-30", repeats: TaskRepeat.yearly), task("plain", "2026-11-09"),
        task("limit", "2026-11-09", deadline: "2026-11-12"), task("same", "2026-11-12", deadline: "2026-11-12"), task("gone", deadline: "2026-11-07"),
        task("practice", "2026-11-10"), task("closed", done: true, deadline: "2026-11-09"),
    ], deliveries: ["practice"], today: day, calendar: calendar)
    try checks.check("«Que no se te olvide»: near birthdays, deliveries and deadlines, by day",
        memos.map(\.id) == ["gone", "practice", "cumple", "limit"] && memos.map(\.daysLeft) == [-1, 2, 3, 4] && memos.map(\.yearly) == [false, false, true, false] && memos[2].day == "2026-11-11")
    try checks.check("Asked for further, the yearly dates of those days and nothing else",
        TaskMemo.upcoming([task("cumple", "2025-11-11", repeats: TaskRepeat.yearly), task("far", "2025-12-30", repeats: TaskRepeat.yearly), task("limit", deadline: "2026-12-20")], today: day, calendar: calendar, yearly: 70).map(\.id) == ["cumple", "far"])
    let said: [(TaskRule, String, String, String)] = [
        (TaskRule(.week, days: [1]), "FREQ=WEEKLY;BYDAY=MO", "every monday", "cada lunes"), (TaskRule(.week, days: [4, 1]), "FREQ=WEEKLY;BYDAY=MO,TH", "every monday, thursday", "cada lunes y jueves"),
        (TaskRule(.week, days: [1, 2, 3, 4, 5]), "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "every weekday", "entre semana"), (TaskRule(.day), "FREQ=DAILY", "every day", "cada día"),
        (TaskRule(.month, interval: 3), "FREQ=MONTHLY;INTERVAL=3", "every 3 months", "cada 3 meses"), (TaskRule(.year), "FREQ=YEARLY", "every year", "cada año"), (TaskRule(.week, days: [6, 7]), "FREQ=WEEKLY;BYDAY=SA,SU", "every saturday, sunday", "cada fin de semana"),
    ]
    try checks.check("How often: as calendars write it, as Todoist reads it and as it is said", said.allSatisfy { $0.0.text == $0.1 && TaskRule($0.1) == $0.0 && $0.0.todoist == $0.2 && $0.0.spanish == $0.3 }
        && ["", "cada lunes", "FREQ=HOURLY", "FREQ=DAILY;BYDAY=MO", "FREQ=WEEKLY;BYDAY=XX", "FREQ=DAILY;INTERVAL=0"].allSatisfy { TaskRule($0) == nil })
    let spring = Harness.date("2027-03-27T22:30:00Z")
    try checks.check("New year, leap years and clock changes count whole days",
        TaskRepeat.next("2024-02-29", from: day, calendar: calendar) == "2028-02-29" && TaskRepeat.next("2025-01-02", from: Harness.date("2026-12-31T10:00:00Z"), calendar: calendar) == "2027-01-02"
        && TaskSuggestion.first(in: [task("a", "2027-03-28")], today: spring, calendar: madrid)?.reason == "Lo primero, vence mañana")
}
private let madrid: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }()
