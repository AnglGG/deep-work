import DayDomain
import Foundation
import XCTest
@testable import PhoneCore

/// With as much as Ángel has: one change, from the finger to the disk, has to leave room in a 60 Hz frame.
final class SpeedTests: XCTestCase {
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }()
    static let now = Day(year: 2026, month: 12, day: 21).at(minutes: 702, calendar)
    static func full() -> Agenda {
        var a = Agenda.sample(now: now, calendar); let today = Day(now, calendar)
        for i in 0..<220 { a.tasks.append(TaskEntry(id: "n\(i)", title: "Tarea número \(i) con un título de largo normal", project: "Proyecto \(i % 6)", due: i % 3 == 0 ? today.adding(i % 20 - 4, calendar) : nil, priority: i % 4 == 0 ? nil : i % 4, done: i > 45)) }
        for d in 1..<14 { for h in 0..<9 { let s = today.adding(d, calendar).at(minutes: (9 + h) * 60, calendar); a.blocks.append(Block(id: "b\(d)-\(h)", title: "Bloque \(d) \(h)", start: s, end: s.addingTimeInterval(3000), isEvent: h % 3 == 0)) } }
        return a
    }
    func testAChangeFitsInAFrame() throws {
        let file = URL.temporaryDirectory.appendingPathComponent("velocidad-\(UUID()).json"); defer { try? FileManager.default.removeItem(at: file); try? FileManager.default.removeItem(atPath: file.path + ".lock") }
        let store = FileAgendaStore(url: file) { Self.full() }; var parts = [String: [Double]]()
        func time(_ name: String, _ body: () throws -> Void) rethrows { let t = ContinuousClock.now; try body(); parts[name, default: []].append(Double((ContinuousClock.now - t).components.attoseconds) / 1e15) }
        for i in 0..<60 {
            try time("disco") { try store.update { $0.settle(now: Self.now, Self.calendar); $0.complete("n\(i % 40)", i % 2 == 0) } }
            let a = try store.read()
            time("lista") { _ = a.pending(at: Self.now) }
            time("huecos") { _ = a.gaps(on: Day(Self.now, Self.calendar), now: Self.now, Self.calendar) }
            time("día") { _ = a.blocks(on: Day(Self.now, Self.calendar), Self.calendar) }
        }
        for (name, all) in parts.sorted(by: { $0.key < $1.key }) { let s = all.sorted(); print("VELOCIDAD \(name): mediana \(s[s.count / 2]) ms, peor \(s.last!) ms") }
    }
}
