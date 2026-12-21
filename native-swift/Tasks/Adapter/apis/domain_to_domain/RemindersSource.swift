import Foundation
import EventKit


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
    private let accessLock = NSLock()
    private var syncedAccess: Bool

    public init(listName: String = RemindersSource.defaultList, store: EKEventStore = EKEventStore(), now: @escaping () -> Date = Date.init) {
        self.listName = listName; self.store = store; self.now = now
        self.syncedAccess = Self.authorized
    }

    /// An `EKEventStore` built before Reminders access was granted caches an empty account list until `reset()`.
    private func readyStore() throws -> EKEventStore {
        guard Self.authorized else { throw Self.noAccess }
        accessLock.withLock {
            if !syncedAccess { store.reset(); syncedAccess = true }
        }
        return store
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

    /// The list, created in the default account once access is granted so Siri («Añade X a Deep Work») finds it.
    func list(create: Bool, quiet: Bool = false) throws -> EKCalendar? {
        let store = try readyStore()
        if let found = store.calendars(for: .reminder).first(where: { $0.title == listName }) { return found }
        guard create else { return nil }
        guard let source = store.defaultCalendarForNewReminders()?.source else {
            if quiet { return nil }
            throw TaskSourceError.rejected(status: 0, message: "no hay ninguna cuenta de Recordatorios")
        }
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = listName; calendar.source = source
        do { try store.saveCalendar(calendar, commit: true) } catch {
            if quiet { return nil }
            throw TaskSourceError.rejected(status: 0, message: "no se pudo crear la lista «\(listName)»")
        }
        return calendar
    }

    /// A whole read replaces the cache only when EventKit answered: no list (no account yet) or no answer is an error,
    /// so the tasks already shown stay as they were.
    public func pull(cursor: String?) async throws -> TaskPull {
        guard let calendar = try list(create: true, quiet: true) else {
            throw TaskSourceError.rejected(status: 0, message: "no hay ninguna cuenta de Recordatorios para la lista «\(listName)»")
        }
        let store = try readyStore()
        let since = now().addingTimeInterval(-Self.doneWindow)
        let items: [TaskItem]? = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: store.predicateForReminders(in: [calendar])) { reminders in
                let items = reminders.map { $0.filter { !$0.isCompleted || ($0.completionDate ?? .distantPast) >= since }.map(Self.item) }
                continuation.resume(returning: items)
            }
        }
        guard let items else { throw TaskSourceError.network("Recordatorios no respondió") }
        return TaskPull(items: items, cursor: "full", replacesAll: true)
    }

    public func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? {
        let store = try readyStore()
        return (store.calendarItem(withIdentifier: originID) as? EKReminder).map(Self.item)
    }

    func reminder(_ id: String, in store: EKEventStore) -> EKReminder? { store.calendarItem(withIdentifier: id) as? EKReminder }

    public func apply(_ write: TaskSourceWrite) async throws -> String? {
        let store = try readyStore()
        switch write.change {
        case let .create(title, due, _, _, _):
            return try save(new: title, due: due, priority: 4, notes: nil)
        case let .restore(item):
            return try save(new: item.title, due: item.due, priority: item.priority, notes: item.notes)
        default: break
        }
        guard let id = write.originID, let reminder = reminder(id, in: store) else {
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
        let store = try readyStore()
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = try list(create: true)
        reminder.title = title; reminder.dueDateComponents = Self.components(due); reminder.priority = Self.ekPriority(priority)
        reminder.notes = notes
        do { try store.save(reminder, commit: true) } catch { throw TaskSourceError.rejected(status: 0, message: error.localizedDescription) }
        return reminder.calendarItemIdentifier
    }

    public func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        let store = try readyStore()
        guard let reminder = reminder(originID, in: store) else { return }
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
