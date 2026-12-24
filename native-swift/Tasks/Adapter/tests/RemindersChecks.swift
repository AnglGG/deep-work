import EventKit
import Foundation
@testable import TasksAdapter
import TasksDomain

/// Reminders in memory: one list, answers at once, no EventKit.
final class FakeReminders: ReminderStore {
    var items: [Reminder] = [], refusal: TaskSourceError?, silent = false, saves = 0
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) { completion(refusal == nil) }
    func list(named name: String) throws -> String { if let refusal { throw refusal }; return name }
    func reminders(in list: String) async -> [Reminder]? { silent ? nil : items }
    func reminder(_ id: String) throws -> Reminder? { if let refusal { throw refusal }; return items.first { $0.id == id } }
    func save(_ reminder: Reminder, in listName: String) throws -> String {
        if let refusal { throw refusal }
        saves += 1
        var saved = reminder
        if saved.id.isEmpty { saved.id = "r\(saves)" }
        saved.modified = Date(timeIntervalSince1970: Double(saves))
        items.removeAll { $0.id == saved.id }; items.append(saved)
        return saved.id
    }
    func remove(_ id: String) throws { if let refusal { throw refusal }; items.removeAll { $0.id == id } }
}

func remindersChecks(_ checks: Checks, _ root: URL) async throws {
    let store = FakeReminders(), now = ISO8601DateFormatter().date(from: "2026-11-08T10:00:00Z")!
    let source = RemindersSource(store: store, now: { now }, calendar: testCalendar)
    let sync = try engine(root, "reminders", [source])

    // A birthday through the engine: a yearly reminder, undone and restored as such.
    let create = TaskWrite(.create(title: "Cumpleaños de Luis", due: TaskDue(date: "2027-03-14"), origin: .reminders, parent: nil, place: TaskRepeat.yearly))
    let made = await sync.confirm(units: [TaskWriteUnit(title: "Cumpleaños", writes: [create])]).first
    try checks.check("A birthday is written as a reminder of every year and read back as one", made?.status == .applied
        && store.items.map(\.repeats) == [TaskRepeat.yearly] && store.items.first?.due == TaskDue(date: "2027-03-14")
        && sync.store.item(id: create.taskID)?.repeats == TaskRepeat.yearly)
    let cleared = await sync.confirm(units: [TaskWriteUnit(title: "Quitar fecha", writes: [TaskWrite(.setDue(nil), taskID: create.taskID)])]).first
    try checks.check("A reminder that repeats keeps its date: taking it off is refused", cleared.map { if case .failed = $0.status { true } else { false } } == true
        && store.items.first?.due != nil)
    let deleted = await sync.confirm(units: [TaskWriteUnit(title: "Borrar", writes: [TaskWrite(.delete, taskID: create.taskID)])]).first!
    let gone = store.items.isEmpty
    _ = await sync.undo(unitID: deleted.id)
    try checks.check("Undoing its deletion brings it back every year", gone && store.items.map(\.repeats) == [TaskRepeat.yearly])

    let linked = await sync.confirm(units: [TaskWriteUnit(title: "Leer", writes: [TaskWrite(.create(title: "Leer", due: nil, origin: .reminders, parent: nil, link: "https://a.es/b"))])]).first!
    try checks.check("Reminders keeps the link in its notes, and undoing the capture leaves nothing", store.items.last?.notes == "https://a.es/b" && sync.store.items.contains { $0.link == "https://a.es/b" })
    _ = await sync.undo(unitID: linked.id)
    try checks.check("…nothing at all", !store.items.contains { $0.title == "Leer" })

    // Dates of a plain reminder: set, move, clear, each undone; a refusal leaves it as it was.
    store.items = [Reminder(id: "a", title: "Comprar pilas", due: TaskDue(date: "2026-11-05", time: "18:00"), priority: 1)]
    await sync.refresh()
    let task = sync.store.items.first { $0.title == "Comprar pilas" }!
    for due in [TaskDue(date: "2026-11-09", time: "18:00"), TaskDue(date: "2026-11-08"), nil] {
        let unit = await sync.confirm(units: [TaskWriteUnit(title: "Fecha", writes: [TaskWrite(.setDue(due), taskID: task.id)])]).first!
        let written = store.items.first?.due
        _ = await sync.undo(unitID: unit.id)
        try checks.check("Date \(due?.date ?? "off"): written, and undone to what it was", unit.status == .applied && written == due
            && store.items.first?.due == task.due && store.items.first?.priority == 1)
    }
    store.refusal = .rejected(status: 0, message: "sin acceso")
    let refused = await sync.confirm(units: [TaskWriteUnit(title: "Fecha", writes: [TaskWrite(.setDue(TaskDue(date: "2026-11-09")), taskID: task.id)])]).first
    try checks.check("Without access the date is not lost here either", refused.map { if case .failed = $0.status { true } else { false } } == true
        && sync.store.item(id: task.id)?.due == task.due)
    store.refusal = nil; store.silent = true
    let answered = (try? await source.pull(cursor: nil)) != nil
    try checks.check("No answer is an error, never an empty list", !answered)
    store.silent = false

    let weekly = try await source.apply(TaskSourceWrite(operationID: "w", change: .create(title: "Sacar la basura", due: TaskDue(date: "2026-11-09"), origin: .reminders, parent: nil, repeats: "FREQ=WEEKLY;BYDAY=MO,SU"), origin: .reminders, originID: nil, localID: "w"))
    let rule = EventKitReminders.rule(TaskRule("FREQ=WEEKLY;BYDAY=MO,SU")!)
    try checks.check("One that repeats, in Reminders: how often, and EventKit's week that begins on Sunday", store.items.first { $0.id == weekly }?.repeats == "FREQ=WEEKLY;BYDAY=MO,SU" && source.repeats(.reminders)
        && rule.frequency == .weekly && Set(rule.daysOfTheWeek?.map(\.dayOfTheWeek.rawValue) ?? []) == [1, 2])
    // Deleted and brought back, it repeats as it did; read from EventKit the same text it is written with.
    let trash = await sync.confirm(units: [TaskWriteUnit(title: "Basura", writes: [TaskWrite(.create(title: "Basura", due: TaskDue(date: "2026-11-09"), origin: .reminders, parent: nil, repeats: "FREQ=WEEKLY;BYDAY=MO"))])]).first!
    let binned = await sync.confirm(units: [TaskWriteUnit(title: "Borrar", writes: [TaskWrite(.delete, taskID: trash.writes[0].taskID)])]).first!, away = !store.items.contains { $0.title == "Basura" }
    _ = await sync.undo(unitID: binned.id)
    try checks.check("Undoing the deletion of one that repeats every week brings it back every week", away && store.items.filter { $0.title == "Basura" }.map(\.repeats) == ["FREQ=WEEKLY;BYDAY=MO"])
    let fifth = TaskDue(date: "2026-11-05"), said = ["FREQ=DAILY", "FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,SU", "FREQ=MONTHLY;INTERVAL=3", "FREQ=YEARLY;INTERVAL=2"]
    func monthly(on days: [NSNumber]?, week: [EKRecurrenceDayOfWeek]? = nil, end: EKRecurrenceEnd? = nil) -> String? {
        EventKitReminders.often(EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, daysOfTheWeek: week, daysOfTheMonth: days, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end), due: fifth)?.text
    }
    try checks.check("How often, read from EventKit as it was written", said.map { EventKitReminders.often(EventKitReminders.rule(TaskRule($0)!), due: fifth)?.text } == said && monthly(on: [5]) == "FREQ=MONTHLY")
    try checks.check("…and what a rule here cannot say is not made up", monthly(on: [20]) == nil && monthly(on: nil, week: [EKRecurrenceDayOfWeek(.friday, weekNumber: -1)]) == nil && monthly(on: nil, end: EKRecurrenceEnd(occurrenceCount: 3)) == nil)
    // A birthday left unticked would not warn next year; other yearly reminders stay overdue.
    store.items = [Reminder(id: "b", title: "Cumpleaños de Marta", due: TaskDue(date: "2026-11-07"), repeats: TaskRepeat.yearly),
                   Reminder(id: "h", title: "Cumple de Eva", due: TaskDue(date: "2026-11-08"), repeats: TaskRepeat.yearly),
                   Reminder(id: "l", title: "Cumpleaños de Leo", due: TaskDue(date: "2024-02-29"), repeats: TaskRepeat.yearly),
                   Reminder(id: "s", title: "Renovar el seguro", due: TaskDue(date: "2026-11-01"), repeats: TaskRepeat.yearly)]
    let days = Dictionary(uniqueKeysWithValues: try await source.pull(cursor: nil).items.map { ($0.originID, $0.due?.date ?? "") })
    try checks.check("A past birthday moves to its next one, today's stays, and only birthdays move (\(days))",
        days == ["b": "2027-11-07", "h": "2026-11-08", "l": "2028-02-29", "s": "2026-11-01"]
        && Set(store.items.compactMap { $0.due?.date }) == Set(days.values))
}
