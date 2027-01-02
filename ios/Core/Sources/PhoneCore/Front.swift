import Foundation

/// What goes before the list of what he has to do: dates that are now, and those that ask for something while there is time.
public enum FrontRow: Identifiable, Equatable, Sendable {
    case date(Reminder, Day), asks(AheadRow)
    public var id: String { switch self { case let .date(reminder, _): reminder.id; case let .asks(row): "pide-" + row.id } }
}
/// Worked out once for each drawing: what is there is nowhere else, and what does not fit there is not lost.
public struct Front: Equatable, Sendable {
    public var rows: [FrontRow] = []
    /// The other dates, for the end of the list.
    public var later: [FrontRow] = []
    /// The tasks that a row of it speaks of.
    public var tasks: Set<String> = []
}
extension Agenda {
    /// Brief: what went by or is today, then what can be dealt with now, then what comes in three days.
    public func front(now: Date, _ calendar: Calendar, most: Int = 3) -> Front {
        let today = Day(now, calendar), soon = strangers(from: today, calendar).map { (reminder: $0, day: $0.next(from: today, calendar)) }.filter { $0.day.days(since: today, calendar) <= 3 }
        // A plan with something to do is in the list with it, under «Más tarde», until its day comes.
        let own = upcoming(from: today, calendar).filter { !$0.reminder.isPlan || $0.reminder.takes(today) || pending($0.reminder, at: now).isEmpty }
        let dates = soon.isEmpty ? own : (own + soon).sorted { ($0.day, $0.reminder.id) < ($1.day, $1.reminder.id) }, over = dates.prefix { $0.day <= today }.prefix(most)
        let asks = asking(now: now, calendar).prefix(most - over.count), keys = Set(asks.map(\.offer.key))
        // The same one with its button is enough.
        func key(_ title: String, _ day: Day, date: Bool, contact: String? = nil) -> String? { Ahead.read(title, date: date).map { Ahead(kind: $0, title: title, day: day, contact: contact).key } }
        let rest = keys.isEmpty ? Array(dates.dropFirst(over.count)) : dates.dropFirst(over.count).filter { one in !asks.contains { $0.day == one.day && (Ahead(kind: $0.kind, title: "", day: $0.day).isNamed(in: one.reminder.title) || Ahead.person(one.reminder.title).map { .birthday($0) } == $0.kind) } && !(key(one.reminder.title, one.day, date: true, contact: one.reminder.contact).map(keys.contains) ?? false) }
        let near = rest.prefix { $0.day > today && $0.day.days(since: today, calendar) <= 3 }.prefix(most - over.count - asks.count)
        func row(_ one: (reminder: Reminder, day: Day)) -> FrontRow { .date(one.reminder, one.day) }
        return Front(rows: over.map(row) + asks.map(FrontRow.asks) + near.map(row), later: rest.dropFirst(near.count).map(row),
                     tasks: keys.isEmpty ? [] : Set(tasks.filter { task in !task.done && task.due.flatMap { key(task.title, $0, date: false) }.map(keys.contains) == true }.map(\.id)))
    }
}
