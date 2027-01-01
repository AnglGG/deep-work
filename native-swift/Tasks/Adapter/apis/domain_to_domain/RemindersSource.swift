import Foundation

/// Apple Reminders as an origin: one list, «Deep Work» (Siri: «Añade comprar pilas a Deep Work», the Watch, the share
/// sheet on the iPhone). It is read whole on every refresh (open reminders and those done in the last week); writes go
/// straight to EventKit, which syncs them through iCloud. Needs full access to Reminders: without it the origin stays
/// off with its reason, and nothing else asks. Birthdays live here as yearly reminders, so they reach the iPhone too.
public final class RemindersSource: TaskSource {
    public static let defaultList = "Deep Work"
    /// Done reminders older than this are left out of a read.
    static let doneWindow: TimeInterval = 7 * 86_400
    let store: ReminderStore
    public let listName: String
    let now: () -> Date, calendar: Calendar

    public convenience init(listName: String = RemindersSource.defaultList) {
        self.init(listName: listName, store: EventKitReminders(), now: Date.init, calendar: .current)
    }
    init(listName: String = RemindersSource.defaultList, store: ReminderStore, now: @escaping () -> Date, calendar: Calendar) {
        self.listName = listName; self.store = store; self.now = now; self.calendar = calendar
    }

    public var cursorKey: String { "reminders" }
    public func handles(_ origin: TaskOrigin) -> Bool { origin == .reminders }

    public static var authorized: Bool { EventKitReminders.authorized }
    public static var undetermined: Bool { EventKitReminders.undetermined }
    /// The system's own dialog, once; `completion` with the answer, off the main thread.
    public func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) { store.requestAccess(completion) }

    /// A whole read replaces the cache only when EventKit answered: no list (no account yet) or no answer is an error,
    /// so the tasks already shown stay as they were.
    public func pull(cursor: String?) async throws -> TaskPull {
        let list = try store.list(named: listName)
        guard var reminders = await store.reminders(in: list) else { throw TaskSourceError.network("Recordatorios no respondió") }
        let since = now().addingTimeInterval(-Self.doneWindow)
        for index in reminders.indices { reminders[index] = rolledForward(reminders[index]) }
        let items = reminders.filter { !$0.completed || ($0.completedAt ?? .distantPast) >= since }.map(Self.item)
        return TaskPull(items: items, cursor: "full", replacesAll: true)
    }

    /// A birthday nobody ticked keeps its past date, and EventKit would not warn again next year: it moves to its next
    /// one. Only birthdays: any other yearly reminder («Renovar el seguro») stays overdue until it is done.
    func rolledForward(_ reminder: Reminder) -> Reminder {
        guard reminder.repeats == TaskRepeat.yearly, !reminder.completed, let due = reminder.due, TaskRepeat.isBirthday(reminder.title),
              let next = TaskRepeat.next(due.date, from: now(), calendar: calendar), next != due.date else { return reminder }
        var moved = reminder
        moved.due = TaskDue(date: next, time: due.time)
        return (try? store.save(moved, in: listName)) != nil ? moved : reminder
    }

    public func repeats(_ origin: TaskOrigin) -> Bool { true }
    public func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool { false }
    public func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { try store.reminder(originID).map(Self.item) }

    public func apply(_ write: TaskSourceWrite) async throws -> String? {
        switch write.change {
        case let .create(title, due, _, _, place, link, repeats):
            return try store.save(Reminder(title: title, notes: link, due: due, repeats: place == TaskRepeat.yearly ? place : repeats), in: listName)
        case let .restore(item):
            return try store.save(Reminder(title: item.title, notes: item.notes, due: item.due, priority: item.priority,
                                           repeats: item.repeats.flatMap { $0 == TaskRepeat.yearly || TaskRule($0) != nil ? $0 : nil }), in: listName)
        default: break
        }
        guard let id = write.originID, var reminder = try store.reminder(id) else {
            throw TaskSourceError.rejected(status: 404, message: "ya no existe en Recordatorios")
        }
        switch write.change {
        case .complete: reminder.completed = true
        case .uncomplete: reminder.completed = false
        case let .setTitle(title): reminder.title = title
        case let .setDue(due):
            if due == nil, reminder.repeats != nil { throw TaskSourceError.rejected(status: 0, message: "se repite: necesita una fecha") }
            reminder.due = due
        case let .setPriority(value): reminder.priority = value
        case .setLabel: throw TaskSourceError.rejected(status: 0, message: "Recordatorios no tiene etiquetas")
        case .delete: try store.remove(id); return nil
        case .setEstimate, .setStatus, .take, .leave, .move, .create, .restore: return nil
        }
        _ = try store.save(reminder, in: listName)
        return nil
    }

    public func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        if try store.reminder(originID) != nil { try store.remove(originID) }
    }

    /// EventKit answers every write at once: a create is never left without its answer.
    public func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }

    static func item(_ reminder: Reminder) -> TaskItem {
        var item = TaskItem(origin: .reminders, originID: reminder.id, title: reminder.title, priority: reminder.priority, due: reminder.due,
                            completed: reminder.completed, version: ISO8601DateFormatter().string(from: reminder.modified),
                            url: "x-apple-reminderkit://REMCDReminder/" + reminder.id)
        item.completedAt = reminder.completedAt.map { ISO8601DateFormatter().string(from: $0) }
        item.notes = reminder.notes; item.repeats = reminder.repeats
        return item
    }
}
