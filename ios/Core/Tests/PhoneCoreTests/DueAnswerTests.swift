import XCTest
@testable import PhoneCore

/// «Hecha» and «Mañana» on the notices of a single thing.
final class DueAnswerTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    private let today = Day(year: 2026, month: 12, day: 21)
    override func setUp() { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")! }
    private var now: Date { today.at(minutes: 565, calendar) }
    private let luz = TaskEntry(id: "luz", title: "Pagar la luz", due: Day(year: 2026, month: 12, day: 21))
    private func reminder(_ id: String, _ days: Int, yearly: Bool = false) -> Reminder { Reminder(id: id, title: "Cumpleaños de Marta", day: today.adding(days, calendar), yearly: yearly) }
    private func alone(_ a: Agenda) -> DueThing? { NoticePlan.make(a.plain, now: today.at(minutes: 480, calendar), calendar)[0].alone }

    func testWhatEachOneOffers() {
        XCTAssertEqual(alone(Agenda(tasks: [luz])), DueThing(id: "luz", task: true, moves: true))
        for days in [0, 3] {
            XCTAssertEqual(alone(Agenda(reminders: [reminder("p3", days)])), DueThing(id: "p3", task: false, moves: false))
            XCTAssertNil(alone(Agenda(reminders: [reminder("m", days, yearly: true)]))); XCTAssertNil(alone(Agenda(reminders: [reminder("event:x", days)])))
        }
        XCTAssertNil(alone(Agenda(tasks: [luz], reminders: [reminder("p3", 0)])), "of several there is nothing to press")
    }
    /// Todoist would refuse another day, and the notice would be gone with nothing done.
    func testOneThatRepeatsIsOnlyDone() {
        var water = luz; water.repeats = true; var a = Agenda(tasks: [water]); let before = a, thing = DueThing(id: "luz", task: true, moves: false)
        XCTAssertEqual(alone(a), thing); XCTAssertEqual(NoticePlan.make(a.plain, now: today.at(minutes: 480, calendar), calendar)[0].buttons, "entrega")
        a.answer(thing, .tomorrow, now: now, calendar); XCTAssertEqual(a, before)
        a.answer(thing, .done, now: now, calendar); XCTAssertEqual(a.task("luz")?.done, true)
    }
    func testTomorrowIsAtTheSameHour() {
        var call = luz; call.time = "17:30"; var a = Agenda(tasks: [call]); a.answer(DueThing(id: "luz", task: true, moves: true), .tomorrow, now: now, calendar)
        XCTAssertEqual(a.task("luz")?.due, today.adding(1, calendar)); XCTAssertEqual(a.task("luz")?.time, "17:30")
    }
    func testTheyDoWhatTheySay() {
        let start = Agenda(tasks: [luz], reminders: [reminder("p3", 0)]), task = DueThing(id: "luz", task: true, moves: true), delivery = DueThing(id: "p3", task: false, moves: false)
        func press(_ a: Agenda, _ thing: DueThing, _ answer: DueAnswer) -> Agenda { var a = a; a.answer(thing, answer, now: now, calendar); return a }
        let later = press(start, task, .tomorrow), done = press(start, task, .done), given = press(start, delivery, .done)
        XCTAssertEqual(later.task("luz")?.due, today.adding(1, calendar)); XCTAssertEqual(done.task("luz")?.done, true)
        XCTAssertEqual(given.reminders, []); XCTAssertEqual(given.removed, ["p3"]); XCTAssertEqual(press(start, delivery, .tomorrow), start)
        // Pressed late.
        for (a, thing) in [(later, task), (done, task), (given, delivery), (Agenda(), task), (Agenda(), delivery)] { for answer in [DueAnswer.done, .tomorrow] { XCTAssertEqual(press(a, thing, answer), a) } }
    }
}
