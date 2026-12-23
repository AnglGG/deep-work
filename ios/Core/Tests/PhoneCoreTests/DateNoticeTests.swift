import XCTest
@testable import PhoneCore

/// The one notice at nine, and what becomes of it once given.
final class DateNoticeTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    private let today = Day(year: 2026, month: 12, day: 21)
    override func setUp() { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")! }
    private func at(_ h: Double) -> Date { today.at(minutes: Int(h * 60), calendar) }
    private var agenda: Agenda {
        Agenda(tasks: [TaskEntry(id: "luz", title: "Pagar la luz", due: today), TaskEntry(id: "otra", title: "Otro día", due: today.adding(1, calendar))],
               reminders: [Reminder(id: "marta", title: "Cumpleaños de Marta", day: Day(year: 1990, month: 12, day: 21), yearly: true), Reminder(id: "p3", title: "Entrega de la Práctica 3", day: today, minutes: 23 * 60 + 59)])
    }
    private func nine(_ a: Agenda) -> [PlannedNotice] { NoticePlan.make(a, now: at(8), calendar).filter { $0.at == NoticePlan.nine(today, calendar) } }

    func testOneNoticeWithEverythingWhatHasAnHourFirst() {
        let all = nine(agenda); XCTAssertEqual(all.count, 1); XCTAssertEqual(all[0].id, "hoy-2026-12-21"); XCTAssertEqual(all[0].title, "Hoy: 3 cosas")
        XCTAssertEqual(all[0].body, "23:59 · Entrega de la Práctica 3\nCumpleaños de Marta\nPagar la luz"); XCTAssertEqual(all[0].things.map(\.id), ["p3", "marta", "luz"])
        XCTAssertEqual(NoticePlan.make(agenda, now: at(8), calendar).filter { $0.id.hasPrefix("hoy-") }.count, 3, "today, tomorrow and next year's birthday")
    }
    /// Put right it goes on top again, and in one pile it would hide the one with «Empezar».
    func testTheDayAndTheBlocksAreTwoPiles() {
        var a = agenda; a.blocks = [Block(id: "b", title: "B", start: at(10), end: at(11)), Block(id: "r", title: "R", start: at(12), end: at(13), isEvent: true, join: URL(string: "https://meet.example.com/x"))]
        let all = NoticePlan.make(a, now: at(8), calendar), hours = all.filter { $0.block != nil }
        XCTAssertEqual(hours.count, 2); XCTAssertEqual(Set(hours.map(\.pile)).count, 1); XCTAssertEqual(Set(all.filter { $0.block == nil }.map(\.pile)).count, 1); XCTAssertNotEqual(nine(a)[0].pile, hours[0].pile)
    }
    func testAloneItSaysItsName() {
        var a = agenda; a.reminders = []; XCTAssertEqual(nine(a).map(\.title), ["Pagar la luz"]); XCTAssertEqual(nine(a)[0].body, "Es para hoy")
        a = agenda; a.tasks = []; a.reminders.removeLast(); XCTAssertEqual(nine(a).map(\.title), ["Hoy cumple Marta"])
        a = agenda; a.tasks = []; a.reminders.removeFirst(); XCTAssertEqual(nine(a)[0].title, "Entrega de la Práctica 3"); XCTAssertEqual(nine(a)[0].body, "Hoy a las 23:59")
        // The same thing as a task and as a delivery is one.
        a.tasks = [TaskEntry(id: "p3", title: "Entrega de la Práctica 3", due: today)]; XCTAssertEqual(nine(a)[0].things.count, 1)
        XCTAssertEqual(nine(Agenda()), [])
    }
    func testGivenItFollowsWhatIsDoneAndNothingElse() {
        let given = nine(agenda)[0]; var a = agenda
        func again(_ h: Double = 12) -> PlannedNotice? { NoticePlan.again(given.id, given.things.map(\.id), a, now: at(h), calendar) }
        XCTAssertEqual(again(), given, "nothing has changed: nothing to say")
        a.tasks.append(TaskEntry(id: "nueva", title: "Apuntada a las once", due: today)); XCTAssertEqual(again(), given, "what he writes later is not in it")
        a.complete("luz", true); XCTAssertEqual(again()?.title, "Hoy: 2 cosas"); XCTAssertEqual(again()?.body, "23:59 · Entrega de la Práctica 3\nCumpleaños de Marta")
        a.removeReminder("p3"); XCTAssertEqual(again()?.title, "Hoy cumple Marta")
        a.removeReminder("marta"); XCTAssertNil(again())
        a = agenda; a.setDue("luz", today.adding(1, calendar)); XCTAssertEqual(again()?.things.map(\.id), ["p3", "marta"])
        a = agenda; XCTAssertNil(again(30), "yesterday's")
        XCTAssertFalse(NoticePlan.make(a, now: at(9.5), calendar).contains { $0.id == given.id }, "given, it is not scheduled again")
    }
    /// «Sí, apúntalo» can be pressed until the birthday, not only the day it came.
    func testThePresentCanBeWrittenDownUntilTheBirthday() {
        var a = Agenda(reminders: [Reminder(id: "m", title: "Cumpleaños de Marta", day: Day(year: 1990, month: 12, day: 24), yearly: true)]); let given = NoticePlan.make(a, now: at(8), calendar)[0]
        func again(_ h: Double) -> PlannedNotice? { NoticePlan.again(given.id, [], a, now: at(h), calendar) }
        XCTAssertNotNil(given.offer); XCTAssertEqual(given.title, "Marta cumple el jueves", "true on any of those days"); for h in [12.0, 36, 60, 71] { XCTAssertEqual(again(h), given) }; XCTAssertNil(again(73), "that day it is said otherwise")
        a.tasks = [given.offer!]; XCTAssertNil(again(36), "written down"); XCTAssertFalse(NoticePlan.make(a, now: at(36), calendar).contains { $0.id == given.id })
    }
    func testThreeDaysAheadToo() {
        var a = Agenda(reminders: [Reminder(id: "p", title: "Entrega", day: today.adding(3, calendar))]); let id = NoticePlan.make(a, now: at(8), calendar)[0].id
        XCTAssertEqual(NoticePlan.again(id, [], a, now: at(12), calendar)?.title, "Entrega, en 3 días"); XCTAssertNil(NoticePlan.again(id, [], a, now: at(36), calendar))
        a.removeReminder("p"); XCTAssertNil(NoticePlan.again(id, [], a, now: at(12), calendar))
    }
}
