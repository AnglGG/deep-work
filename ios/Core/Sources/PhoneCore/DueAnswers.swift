import Foundation

/// What a notice with a single thing can settle: «Hecha», and if `moves` also «Mañana». `task`: or a delivery.
public struct DueThing: Codable, Equatable, Sendable { public var id: String, task: Bool, moves: Bool }
public enum DueAnswer: String, Sendable { case done = "hecha", tomorrow = "manana" }

extension Agenda {
    /// nil: a birthday, or an all-day event, that belongs to the calendar and nothing here can end.
    func settles(_ id: String) -> DueThing? {
        if let task = task(id) { return task.done ? nil : DueThing(id: id, task: true, moves: task.repeats != true) }
        return reminders.contains { $0.id == id && !$0.yearly && !id.hasPrefix("event:") } ? DueThing(id: id, task: false, moves: false) : nil
    }
    /// Perhaps pressed late: what was done, deleted or put off since stays as it is.
    public mutating func answer(_ thing: DueThing, _ answer: DueAnswer, now: Date, _ calendar: Calendar) {
        let today = Day(now, calendar)
        guard let own = settles(thing.id), own.task == thing.task else { return }
        guard own.task else { if answer == .done { removeReminder(thing.id) }; return }
        guard let old = task(thing.id), let due = old.due, due <= today else { return }
        if answer == .done { return complete(thing.id, true) }
        guard own.moves else { return }
        setDue(thing.id, today.adding(1, calendar))
        // The same thing a day later: at its hour.
        if let i = tasks.firstIndex(where: { $0.id == thing.id }) { tasks[i].time = old.time }
    }
}
