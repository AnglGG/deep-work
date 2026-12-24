import Foundation
import EventKit

/// Apple Reminders through EventKit.
final class EventKitReminders: ReminderStore {
    private let events = EKEventStore()
    private let accessLock = NSLock()
    private var syncedAccess = EventKitReminders.authorized

    static var authorized: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    static var undetermined: Bool { EKEventStore.authorizationStatus(for: .reminder) == .notDetermined }
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) {
        events.requestFullAccessToReminders { granted, _ in completion(granted) }
    }

    private static func refused(_ message: String) -> TaskSourceError { .rejected(status: 0, message: message) }
    /// An `EKEventStore` built before Reminders access was granted caches an empty account list until `reset()`.
    private func ready() throws -> EKEventStore {
        guard Self.authorized else { throw Self.refused("sin acceso: actívalo en Ajustes del Sistema › Privacidad › Recordatorios") }
        accessLock.withLock {
            if !syncedAccess { events.reset(); syncedAccess = true }
        }
        return events
    }
    private func calendar(named name: String) throws -> EKCalendar {
        let store = try ready()
        if let found = store.calendars(for: .reminder).first(where: { $0.title == name }) { return found }
        guard let source = store.defaultCalendarForNewReminders()?.source else { throw Self.refused("no hay ninguna cuenta de Recordatorios para la lista «\(name)»") }
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = name; calendar.source = source
        do { try store.saveCalendar(calendar, commit: true) } catch { throw Self.refused("no se pudo crear la lista «\(name)»") }
        return calendar
    }

    func list(named name: String) throws -> String { try calendar(named: name).calendarIdentifier }
    func reminders(in list: String) async -> [Reminder]? {
        guard let store = try? ready(), let calendar = store.calendar(withIdentifier: list) else { return nil }
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: store.predicateForReminders(in: [calendar])) { continuation.resume(returning: $0.map { $0.map(Self.value) }) }
        }
    }
    private func stored(_ id: String) throws -> EKReminder? { try ready().calendarItem(withIdentifier: id) as? EKReminder }
    func reminder(_ id: String) throws -> Reminder? { try stored(id).map(Self.value) }

    func save(_ reminder: Reminder, in listName: String) throws -> String {
        let store = try ready(), target: EKReminder
        if reminder.id.isEmpty {
            target = EKReminder(eventStore: store)
            target.calendar = try calendar(named: listName); target.notes = reminder.notes
            if let rule = reminder.repeats.flatMap { TaskRule($0) } { target.addRecurrenceRule(Self.rule(rule)) }
            if reminder.repeats == TaskRepeat.yearly { target.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)) }
        } else if let found = try stored(reminder.id) { target = found }
        else { throw TaskSourceError.rejected(status: 404, message: "ya no existe en Recordatorios") }
        // Only what changed is written: a due rebuilt from its day and time would drop its time zone.
        let before = Self.value(target)
        if before.title != reminder.title { target.title = reminder.title }
        if before.due != reminder.due { target.dueDateComponents = Self.components(reminder.due) }
        if before.priority != reminder.priority { target.priority = Self.eventKitPriority(reminder.priority) }
        if before.completed != reminder.completed { target.isCompleted = reminder.completed }
        do { try store.save(target, commit: true) } catch { throw Self.refused(error.localizedDescription) }
        return target.calendarItemIdentifier
    }
    func remove(_ id: String) throws {
        guard let reminder = try stored(id) else { return }
        do { try events.remove(reminder, commit: true) } catch { throw Self.refused(error.localizedDescription) }
    }

    // MARK: Mapping

    static func value(_ reminder: EKReminder) -> Reminder {
        let rule = reminder.recurrenceRules?.first
        return Reminder(id: reminder.calendarItemIdentifier, title: reminder.title ?? "", notes: reminder.notes, due: due(reminder.dueDateComponents),
                        priority: priority(reminder.priority), completed: reminder.isCompleted, completedAt: reminder.completionDate,
                        modified: reminder.lastModifiedDate ?? reminder.creationDate ?? Date(timeIntervalSince1970: 0),
                        repeats: rule.map { $0.frequency == .yearly && $0.interval == 1 ? TaskRepeat.yearly : (reminder.recurrenceRules?.count == 1 ? often($0, due: due(reminder.dueDateComponents)) : nil)?.text ?? "sí" })
    }
    /// How often, to put it back as it was after «Deshacer». nil: it says more than a `TaskRule` («el último viernes», «10 veces»).
    static func often(_ rule: EKRecurrenceRule, due: TaskDue?) -> TaskRule? {
        let days = rule.daysOfTheWeek ?? [], dates = rule.daysOfTheMonth?.map(\.intValue) ?? []
        guard rule.recurrenceEnd == nil, days.allSatisfy({ $0.weekNumber == 0 }), days.isEmpty || rule.frequency == .weekly, dates.isEmpty || rule.frequency == .monthly && dates == [due.flatMap { Int($0.date.suffix(2)) } ?? 0],
              [rule.monthsOfTheYear, rule.weeksOfTheYear, rule.daysOfTheYear, rule.setPositions].allSatisfy({ $0?.isEmpty ?? true }) else { return nil }
        let every: TaskRule.Every? = switch rule.frequency { case .daily: .day; case .weekly: .week; case .monthly: .month; case .yearly: .year; @unknown default: nil }
        return every.map { TaskRule($0, interval: rule.interval, days: days.map { ($0.dayOfTheWeek.rawValue + 5) % 7 + 1 }) }
    }
    static func rule(_ rule: TaskRule) -> EKRecurrenceRule {
        let every: EKRecurrenceFrequency = switch rule.every { case .day: .daily; case .week: .weekly; case .month: .monthly; case .year: .yearly }
        // EventKit's week begins on Sunday.
        let days = rule.days.compactMap { EKWeekday(rawValue: $0 % 7 + 1) }.map { EKRecurrenceDayOfWeek($0) }
        return EKRecurrenceRule(recurrenceWith: every, interval: rule.interval, daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
    }
    /// EventKit: 1–4 high, 5 medium, 6–9 low, 0 none.
    static func priority(_ value: Int) -> Int {
        switch value { case 1...4: 1; case 5: 2; case 6...9: 3; default: 4 }
    }
    static func eventKitPriority(_ value: Int) -> Int {
        switch value { case 1: 1; case 2: 5; case 3: 9; default: 0 }
    }
    static func due(_ components: DateComponents?) -> TaskDue? {
        guard let components, let year = components.year, let month = components.month, let day = components.day else { return nil }
        return TaskDue(date: String(format: "%04d-%02d-%02d", year, month, day),
                       time: components.hour.map { String(format: "%02d:%02d", $0, components.minute ?? 0) })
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
