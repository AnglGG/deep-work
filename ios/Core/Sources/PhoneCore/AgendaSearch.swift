import CaptureDomain
import Foundation

/// Something found in the calendar: a block, an appointment, or a date of «Que no se te olvide».
public struct Occasion: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case block, event, date, yearly }
    public var id: String, title: String, project = "", kind: Kind, day: Day
    /// Nil: all day.
    public var start: Date?, end: Date?
    public var past = false
}
public enum Found: Identifiable, Equatable, Sendable {
    case task(TaskEntry), occasion(Occasion)
    public var id: String { switch self { case .task(let t): "tarea-" + t.id; case .occasion(let m): "encontrado-" + m.id } }
}

extension Agenda {
    /// What this phone has with every word of `query` in its title or its project, in the Mac's order.
    public func search(_ query: String, now: Date, _ calendar: Calendar) -> [Found] {
        let today = Day(now, calendar), first = Dictionary(pending(at: now).enumerated().map { ($1.id, $0) }) { a, _ in a }
        // At the same day, as the list has them.
        var all: [(found: Found, row: CaptureRow)] = tasks.sorted { first[$0.id] ?? .max < first[$1.id] ?? .max }.map { t in
            (.task(t), CaptureRow(id: "", title: t.title, project: t.project, hours: t.due.map { DateInterval(start: $0.start(calendar), end: .distantFuture) }, done: t.done))
        }
        all += blocks.map { b in
            let end = max(b.start, b.projectedEnd(at: now))
            return (.occasion(Occasion(id: b.id, title: b.title, project: b.project, kind: b.isEvent ? .event : .block, day: Day(b.start, calendar), start: b.start, end: end, past: end <= now)),
                    CaptureRow(id: "", title: b.title, project: b.project, hours: DateInterval(start: b.start, end: end), series: b.series))
        }
        all += upcoming(from: today, calendar).map { r, day in
            let at = r.minutes.map { day.at(minutes: $0, calendar) }, hours = DateInterval(start: at ?? day.start(calendar), end: at ?? day.end(calendar))
            return (.occasion(Occasion(id: r.id, title: r.title, kind: r.yearly ? .yearly : .date, day: day, start: at, past: hours.end <= now)), CaptureRow(id: "", title: r.title, hours: hours))
        }
        let index = CaptureIndex(all.enumerated().map { n, one in var row = one.row; row.id = "\(n)"; return row })
        return index.find(query, now: now).map { all[Int($0.id)!].found }
    }
}
extension Block {
    /// Google calls each day of a meeting that repeats by the meeting and that day: «abc_20261224T083000Z».
    var series: String {
        guard let cut = id.lastIndex(of: "_") else { return id }
        let day = id[cut...].dropFirst().prefix(8)
        return day.count == 8 && day.allSatisfy(\.isNumber) ? String(id[..<cut]) : id
    }
}
extension Spanish {
    /// The day of something found: «hoy», «ayer», «jueves 24 dic».
    public static func found(_ day: Day, today: Day, _ calendar: Calendar) -> String {
        [-1: "ayer", 0: "hoy", 1: "mañana"][day.days(since: today, calendar)] ?? "\(weekday(day, calendar)) \(day.day) \(shortMonth(day))"
    }
}
