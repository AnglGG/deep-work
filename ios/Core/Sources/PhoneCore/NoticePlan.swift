import Foundation

/// A local notification to schedule.
public struct PlannedNotice: Equatable, Sendable {
    public var id: String, title: String, body: String, day: Day, minutes: Int
    /// The task to write down with «Sí» (a birthday's present).
    public var offer: TaskEntry?
}

/// Birthdays (three days before and that day) and due dates. Nothing else ever notifies.
public enum NoticePlan {
    /// iOS keeps 64 at most: the closest ones win.
    public static func make(_ agenda: Agenda, now: Date, _ calendar: Calendar, limit: Int = 60) -> [PlannedNotice] {
        let today = Day(now, calendar); var all: [PlannedNotice] = []
        for r in agenda.reminders {
            let days = r.yearly ? [r.next(from: today, calendar), r.next(from: r.next(from: today, calendar).adding(1, calendar), calendar)] : [r.day]
            for day in days {
                let gift = r.person.map { TaskEntry(id: "regalo-\(r.id)-\(day.year)", title: "Comprar el regalo de \($0)", due: day) }
                let bought = gift.map { g in agenda.tasks.contains { $0.id == g.id } } ?? true
                all.append(PlannedNotice(id: "\(r.id)-\(day)-antes", title: r.person.map { "\($0) cumple en 3 días" } ?? "\(r.title), en 3 días",
                                         body: bought ? "" : "¿Apunto comprar el regalo?", day: day.adding(-3, calendar), minutes: 10 * 60, offer: bought ? nil : gift))
                all.append(PlannedNotice(id: "\(r.id)-\(day)", title: r.person.map { "Hoy cumple \($0)" } ?? r.title,
                                         body: r.minutes.map { "Hoy a las " + Spanish.clock(minutes: $0) } ?? "", day: day, minutes: 9 * 60))
            }
        }
        for task in agenda.pending(at: now) { if let due = task.due {
            all.append(PlannedNotice(id: "vence-\(task.id)", title: task.title, body: "Es para hoy", day: due, minutes: 9 * 60))
        } }
        return Array(all.filter { $0.day.at(minutes: $0.minutes, calendar) > now }
            .sorted { ($0.day, $0.minutes, $0.id) < ($1.day, $1.minutes, $1.id) }.prefix(limit))
    }
}
