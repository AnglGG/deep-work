import DayDomain
import Foundation
@testable import PhoneCore

/// The day and the hour of these checks, and an agenda with a lot of data.
enum Loaded {
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }()
    static let now = Day(year: 2026, month: 12, day: 21).at(minutes: 702, calendar)
    static func full() -> Agenda {
        var a = Agenda.sample(now: now, calendar); let today = Day(now, calendar)
        for i in 0..<220 { a.tasks.append(TaskEntry(id: "n\(i)", title: "Tarea número \(i) con un título de largo normal", project: "Proyecto \(i % 6)", due: i % 3 == 0 ? today.adding(i % 20 - 4, calendar) : nil, priority: i % 4 == 0 ? nil : i % 4, done: i > 45)) }
        for d in 1..<14 { for h in 0..<9 { let s = today.adding(d, calendar).at(minutes: (9 + h) * 60, calendar); a.blocks.append(Block(id: "b\(d)-\(h)", title: "Bloque \(d) \(h)", start: s, end: s.addingTimeInterval(3000), isEvent: h % 3 == 0)) } }
        return a
    }
}
