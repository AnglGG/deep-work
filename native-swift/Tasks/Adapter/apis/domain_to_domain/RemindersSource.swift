import Foundation
import EventKit
import TasksDomain

/// Apple Reminders as an origin: one list, «Deep Work» (Siri: «Añade comprar pilas a Deep Work», the Watch, the share
/// sheet on the iPhone). It is read whole on every refresh (open reminders and those done in the last week); writes go
/// straight to EventKit, which syncs them through iCloud. Needs full access to Reminders: without it the origin stays
/// off with its reason, and nothing else asks.
public final class RemindersSource: TaskSource {
    public static let defaultList = "Deep Work"
    /// Done reminders older than this are left out of a read.
    static let doneWindow: TimeInterval = 7 * 86_400
    let store: EKEventStore
    public let listName: String
    let now: () -> Date

    public init(listName: String = RemindersSource.defaultList, store: EKEventStore = EKEventStore(), now: @escaping () -> Date = Date.init) {
        self.listName = listName; self.store = store; self.now = now
    }

    public var cursorKey: String { "reminders" }
    public func handles(_ origin: TaskOrigin) -> Bool { origin == .reminders }

    public static var authorized: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    public static var undetermined: Bool { EKEventStore.authorizationStatus(for: .reminder) == .notDetermined }
    /// The system's own dialog, once; `completion` with the answer, off the main thread.
    public func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) {
        store.requestFullAccessToReminders { granted, _ in completion(granted) }
    }

    static let noAccess = TaskSourceError.rejected(status: 0, message: "sin acceso: actívalo en Ajustes del Sistema › Privacidad › Recordatorios")

    /// The list, created in the default account the first time a reminder is written to it.
    func list(create: Bool) throws -> EKCalendar? {
        guard Self.authorized else { throw Self.noAccess }
        if let found = store.calendars(for: .reminder).first(where: { $0.title == listName }) { return found }
        guard create else { return nil }
        guard let source = store.defaultCalendarForNewReminders()?.source else {
            throw TaskSourceError.rejected(status: 0, message: "no hay ninguna cuenta de Recordatorios")
        }
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = listName; calendar.source = source
        do { try store.saveCalendar(calendar, commit: true) } catch { throw TaskSourceError.rejected(status: 0, message: "no se pudo crear la lista «\(listName)»") }
        return calendar
    }

    public func pull(cursor: String?) async throws -> TaskPull {
        guard let calendar = try list(create: false) else { return TaskPull(items: [], cursor: "full", replacesAll: true) }
        let since = now().addingTimeInterval(-Self.doneWindow)
        let items: [TaskItem] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: store.predicateForReminders(in: [calendar])) { reminders in
                let items = (reminders ?? []).filter { !$0.isCompleted || ($0.completionDate ?? .distantPast) >= since }.map(Self.item)
                continuation.resume(returning: items)
            }
        }
        return TaskPull(items: items, cursor: "full", replacesAll: true)
    }

    public func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? {
        guard Self.authorized else { throw Self.noAccess }
        return reminder(originID).map(Self.item)
    }

    func reminder(_ id: String) -> EKReminder? { store.calendarItem(withIdentifier: id) as? EKReminder }

    public func apply(_ write: TaskSourceWrite) async throws -> String? {
        guard Self.authorized else { throw Self.noAccess }
        switch write.change {
        case let .create(title, due, _, _):
            return try save(new: title, due: due, priority: 4, notes: nil)
        case let .restore(item):
            return try save(new: item.title, due: item.due, priority: item.priority, notes: item.notes)
        default: break
        }
        guard let id = write.originID, let reminder = reminder(id) else {
            throw TaskSourceError.rejected(status: 404, message: "ya no existe en Recordatorios")
        }
        switch write.change {
        case .complete: reminder.isCompleted = true
        case .uncomplete: reminder.isCompleted = false
        case let .setTitle(title): reminder.title = title
        case let .setDue(due): reminder.dueDateComponents = Self.components(due)
        case let .setPriority(value): reminder.priority = Self.ekPriority(value)
        case .setEstimate, .setStatus: return nil
        case .setLabel: throw TaskSourceError.rejected(status: 0, message: "Recordatorios no tiene etiquetas")
        case .delete:
            do { try store.remove(reminder, commit: true) } catch { throw TaskSourceError.rejected(status: 0, message: error.localizedDescription) }
            return nil
        case .create, .restore: return nil
        }
        do { try store.save(reminder, commit: true) } catch { throw TaskSourceError.rejected(status: 0, message: error.localizedDescription) }
        return nil
    }

    private func save(new title: String, due: TaskDue?, priority: Int, notes: String?) throws -> String {
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = try list(create: true)
        reminder.title = title; reminder.dueDateComponents = Self.components(due); reminder.priority = Self.ekPriority(priority)
        reminder.notes = notes
        do { try store.save(reminder, commit: true) } catch { throw TaskSourceError.rejected(status: 0, message: error.localizedDescription) }
        return reminder.calendarItemIdentifier
    }

    public func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        guard Self.authorized else { throw Self.noAccess }
        guard let reminder = reminder(originID) else { return }
        do { try store.remove(reminder, commit: true) } catch { throw TaskSourceError.rejected(status: 0, message: error.localizedDescription) }
    }

    /// EventKit answers every write at once: a create is never left without its answer.
    public func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }

    // MARK: Mapping

    static func item(_ reminder: EKReminder) -> TaskItem {
        let modified = reminder.lastModifiedDate ?? reminder.creationDate ?? Date(timeIntervalSince1970: 0)
        var item = TaskItem(origin: .reminders, originID: reminder.calendarItemIdentifier, title: reminder.title ?? "",
                            priority: priority(reminder.priority), due: due(reminder.dueDateComponents), completed: reminder.isCompleted,
                            version: ISO8601DateFormatter().string(from: modified),
                            url: "x-apple-reminderkit://REMCDReminder/" + reminder.calendarItemIdentifier)
        item.completedAt = reminder.completionDate.map { ISO8601DateFormatter().string(from: $0) }
        item.notes = reminder.notes
        return item
    }
    /// EventKit: 1–4 high, 5 medium, 6–9 low, 0 none → Deep Work's 1 (most urgent) … 4 (none).
    static func priority(_ value: Int) -> Int {
        switch value { case 1...4: 1; case 5: 2; case 6...9: 3; default: 4 }
    }
    static func ekPriority(_ value: Int) -> Int {
        switch value { case 1: 1; case 2: 5; case 3: 9; default: 0 }
    }
    static func due(_ components: DateComponents?) -> TaskDue? {
        guard let components, let year = components.year, let month = components.month, let day = components.day else { return nil }
        let date = String(format: "%04d-%02d-%02d", year, month, day)
        guard let hour = components.hour else { return TaskDue(date: date) }
        return TaskDue(date: date, time: String(format: "%02d:%02d", hour, components.minute ?? 0))
    }
    static func components(_ due: TaskDue?) -> DateComponents? {
        guard let due else { return nil }
        let parts = due.date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current, year: parts[0], month: parts[1], day: parts[2])
        if let time = due.time {
            let clock = time.split(separator: ":").compactMap { Int($0) }
            if clock.count == 2 { components.hour = clock[0]; components.minute = clock[1] }
        }
        return components
    }
}
