import CryptoKit
import Foundation

/// The birthdays of his contacts, for this phone to say. They are read again each time and live only in memory: `Agenda.people` is never written, so neither the
/// file, nor iCloud, nor the Mac get to have a name or a date. What is kept of one that has been said or answered is a mark that says nothing (`mark`).
public struct Person: Equatable, Sendable {
    public var id: String, name: String, month: Int, day: Int
    public init(id: String, name: String, month: Int, day: Int) { self.id = id; self.name = name; self.month = month; self.day = day }

    static let prefix = "contacto-"
    /// How far ahead they are looked at: the notice comes ten days before, and is made again whenever the app wakes.
    static let reach = 60
    private var mark: String { Self.prefix + SHA256.hash(data: Data("cumple \(id)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
    /// As a day of the calendar: it is not done nor taken away from here. Without the year he was born, that nobody needs. Those that come soon.
    public static func reminders(_ list: [Person], now: Date, _ calendar: Calendar) -> [Reminder] {
        let today = Day(now, calendar)
        return list.compactMap { one in
            let name = one.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, (1...12).contains(one.month), (1...31).contains(one.day) else { return nil }
            let r = Reminder(id: "event:" + one.mark, title: "Cumpleaños de \(name)", day: Day(year: 2000, month: one.month, day: one.day), yearly: true)
            return r.next(from: today, calendar).days(since: today, calendar) <= reach ? r : nil
        }
    }
}
extension Reminder {
    /// Whose, by its mark; nil: it is not of the contacts.
    var contact: String? { id.hasPrefix("event:" + Person.prefix) ? String(id.dropFirst("event:".count)) : nil }
}
extension Agenda {
    /// The same person: that day, and the words of one name are all in the other («Marta» and «Marta Ruiz»).
    private static func same(_ a: Reminder, _ b: Reminder, from today: Day, _ calendar: Calendar) -> Bool {
        guard a.next(from: today, calendar) == b.next(from: today, calendar) else { return false }
        let one = Set(Ahead.person(a.title).map(Ahead.words) ?? []), other = Set(Ahead.person(b.title).map(Ahead.words) ?? [])
        return !one.isEmpty && !other.isEmpty && (one.isSubset(of: other) || other.isSubset(of: one))
    }
    /// The contacts' that nobody else says, and each once: of two cards of the same person, the one with more of its name.
    func strangers(from today: Day, _ calendar: Calendar) -> [Reminder] {
        guard let people, !people.isEmpty else { return [] }
        let told = (reminders + (further ?? [])).filter { $0.yearly || $0.isEvent }
        return people.sorted { ($1.title.count, $0.id) < ($0.title.count, $1.id) }.reduce(into: []) { all, one in if !(told + all).contains(where: { Self.same($0, one, from: today, calendar) }) { all.append(one) } }
    }
    /// The contacts of whom this birthday of the calendar speaks: what was said or answered of them before it came counts for it.
    func contacts(of birthday: Reminder, from today: Day, _ calendar: Calendar) -> [String] {
        (people ?? []).filter { Self.same($0, birthday, from: today, calendar) }.compactMap(\.contact)
    }
}
