import Foundation

/// One of the things today's notice speaks of: a task that is due, a delivery or a birthday.
public struct DayThing: Equatable, Sendable {
    public var id: String, title: String, minutes: Int?
    /// Alone, what the notice says.
    var alone: String, detail: String
}

extension NoticePlan {
    /// The dates: one notice at nine with all there is that day, and birthdays and deliveries three days ahead. Also the ones gone by that day or before, for `again`.
    static func dates(_ agenda: Agenda, now: Date, _ calendar: Calendar) -> [PlannedNotice] {
        let today = Day(now, calendar); var all: [PlannedNotice] = [], days: [Day: [DayThing]] = [:]
        for r in agenda.reminders {
            for day in r.yearly ? [r.next(from: today, calendar), r.next(from: r.next(from: today, calendar).adding(1, calendar), calendar)] : [r.day] {
                let gift = r.person.map { TaskEntry(id: "regalo-\(r.id)-\(day.year)", title: "Comprar el regalo de \($0)", due: day) }
                let bought = gift.map { g in agenda.tasks.contains { $0.id == g.id } } ?? true
                all.append(PlannedNotice(id: "\(r.id)-\(day)-antes", title: r.person.map { "\($0) cumple el " + Spanish.weekday(day, calendar) } ?? "\(r.title), en 3 días",
                                         body: bought ? "" : "¿Apunto comprar el regalo?", at: day.adding(-3, calendar).at(minutes: 10 * 60, calendar), offer: bought ? nil : gift, alone: agenda.settles(r.id)))
                days[day, default: []].append(DayThing(id: r.id, title: r.title, minutes: r.minutes, alone: r.person.map { "Hoy cumple \($0)" } ?? r.title, detail: r.minutes.map { "Hoy a las " + Spanish.clock(minutes: $0) } ?? ""))
            }
        }
        for task in agenda.pending(at: now) { if let due = task.due, days[due]?.contains(where: { $0.id == task.id }) != true {
            days[due, default: []].append(DayThing(id: task.id, title: task.title, minutes: nil, alone: task.title, detail: "Es para hoy"))
        } }
        return all + days.compactMap { digest($1, in: agenda, on: $0, calendar) }
    }
    /// Just before nine: what begins at nine, a block or a meeting (that says so a minute before), comes after it, and is the one on top.
    static func nine(_ day: Day, _ calendar: Calendar) -> Date { day.at(minutes: 9 * 60, calendar).addingTimeInterval(-61) }
    /// The name is the day's, so there is never a second one.
    private static func digest(_ things: [DayThing], in agenda: Agenda, on day: Day, _ calendar: Calendar) -> PlannedNotice? {
        guard let first = things.first else { return nil }
        // What has an hour goes first; the rest, as it came.
        let list = things.enumerated().sorted { ($0.element.minutes ?? 1440, $0.offset) < ($1.element.minutes ?? 1440, $1.offset) }.map(\.element)
        let lines = list.map { thing in (thing.minutes.map { Spanish.clock(minutes: $0) + " · " } ?? "") + thing.title }
        return PlannedNotice(id: "hoy-\(day)", title: list.count == 1 ? first.alone : "Hoy: \(list.count) cosas", body: list.count == 1 ? first.detail : lines.joined(separator: "\n"),
                             at: nine(day, calendar), things: list, alone: list.count == 1 ? agenda.settles(first.id) : nil)
    }
    /// One already given, as it would be said now: today's, only of what it spoke of (`things`); a birthday's, until that day while its present can be written down.
    /// nil: nothing of it is so any more.
    public static func again(_ id: String, _ things: [String], _ agenda: Agenda, now: Date, _ calendar: Calendar) -> PlannedNotice? {
        let today = Day(now, calendar)
        guard let notice = dates(agenda, now: now, calendar).first(where: { $0.id == id && (Day($0.at, calendar) == today || Day($0.at, calendar) < today && $0.offer?.due.map { $0 > today } == true) }) else { return nil }
        return notice.things.isEmpty ? notice : digest(notice.things.filter { things.contains($0.id) }, in: agenda, on: today, calendar)
    }
}
