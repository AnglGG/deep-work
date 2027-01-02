import CaptureDomain
import SyncDomain
import TasksDomain
import XCTest
@testable import PhoneCore

/// «Bilbao», the 7th, and what it lacks: under its name, in time, and the same on the Mac.
final class PlanTests: XCTestCase {
    let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; c.locale = Locale(identifier: "es_ES"); return c }()
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { Day(year: 2027, month: 1, day: day).at(minutes: hour * 60 + minute, calendar) }
    func day(_ n: Int) -> Day { Day(year: 2027, month: 1, day: n) }
    func agenda() -> Agenda {
        var agenda = Agenda(tasks: [TaskEntry(id: "ir", title: "Cómo ir"), TaskEntry(id: "dormir", title: "Si me quedo a dormir"), TaskEntry(id: "luz", title: "Pagar la luz"), TaskEntry(id: "gym", title: "Ver cuándo voy al gym")])
        agenda.tasks[3].bucket = .someday; agenda.answers = ["reyes": .never, "sanvalentin": .never]
        return agenda
    }
    func notices(_ agenda: Agenda, _ now: Date) -> [PlannedNotice] { NoticePlan.make(agenda, now: now, calendar).filter { $0.ahead == nil } }

    func testWhatIsForItIsUnderItsName() {
        var a = agenda(); let now = at(2, 20), bilbao = a.addPlan("Bilbao", day(7), tasks: ["ir", "dormir"]), ana = a.addPlan("Ana", day(4), until: day(6))
        XCTAssertEqual(a.later(at: now, calendar).map { $0.plan?.title ?? $0.bucket.rawValue }, ["Bilbao", "someday"])
        XCTAssertEqual(a.board(at: now, calendar)[.next]?.map(\.id), ["luz"])
        XCTAssertEqual((3...8).map { n in a.notices(on: day(n), now: now, calendar).filter(\.plan).map(\.title) }, [[], ["Ana"], ["Ana"], ["Ana"], ["Bilbao"], []])
        // In one only; the day it comes it is for now; and what he says is next goes before.
        a.put("ir", in: ana); XCTAssertEqual(a.plan(bilbao)?.tasks, ["dormir"]); XCTAssertEqual(a.plan(of: "ir")?.title, "Ana")
        XCTAssertEqual(a.bucket(a.task("dormir")!, at: at(7, 8), calendar), .next)
        a.place("dormir", .next); XCTAssertEqual(a.bucket(a.task("dormir")!, at: now, calendar), .next)
        a.removePlan(bilbao); XCTAssertNotNil(a.task("dormir")); XCTAssertNil(a.plan(bilbao))
    }

    func testItComesBackInTimeUntilItIsDone() throws {
        var a = agenda(); a.addPlan("Bilbao", day(7), tasks: ["ir", "dormir"])
        var said = notices(a, at(2, 20)).filter { $0.nudge?.key.contains("event:") == true }
        XCTAssertEqual(said.map { Day($0.at, calendar) }, [day(3), day(5), day(6)]); XCTAssertEqual(said[0].title, "Bilbao es el jueves"); XCTAssertEqual(said[2].title, "Bilbao es mañana")
        XCTAssertEqual(said[0].body, "Cómo ir\nSi me quedo a dormir"); XCTAssertEqual(said[0].buttons, "sigue-varias")
        // «Luego», on the 3rd: the morning after, without saying when.
        a.answer(said[0].nudge!, .later, now: at(3, 9), calendar)
        XCTAssertEqual(notices(a, at(3, 9, 1)).filter { $0.nudge?.key.contains("event:") == true }.map { Day($0.at, calendar) }, [day(4), day(5), day(6)])
        a.complete("dormir", true); said = notices(a, at(3, 10)).filter { $0.nudge?.key.contains("event:") == true }
        XCTAssertEqual(said[0].title, "Cómo ir"); XCTAssertEqual(said[0].body, "Bilbao es el jueves."); XCTAssertEqual(said[0].buttons, "sigue")
        a.answer(said[0].nudge!, .done, now: at(4, 9), calendar); XCTAssertEqual(a.task("ir")?.done, true)
        XCTAssertFalse(notices(a, at(4, 10)).contains { $0.nudge?.key.contains("event:") == true })
    }

    func testTheDaySaysWhatItHas() {
        var a = agenda(); a.addPlan("Bilbao", day(7), tasks: ["ir"]); a.blocks = [Block(id: "cena", title: "Cena en Getxo", start: at(7, 21), end: at(7, 23))]
        var today = notices(a, at(6, 20)).first { $0.id == "hoy-2027-01-07" }
        XCTAssertEqual(today?.title, "Hoy, Bilbao"); XCTAssertEqual(today?.body, "21:00 · Cena en Getxo\nFalta: Cómo ir")
        a.tasks.append(TaskEntry(id: "factura", title: "Pasar las facturas", due: day(7))); today = notices(a, at(6, 20)).first { $0.id == "hoy-2027-01-07" }
        XCTAssertEqual(today?.title, "Hoy, Bilbao"); XCTAssertEqual(today?.body.hasSuffix("Pasar las facturas"), true)
        // One notice each morning at most, whatever there is.
        a.addPlan("Londres", day(9), tasks: ["dormir"])
        let mornings = Dictionary(grouping: notices(a, at(2, 20)).filter { $0.block == nil }) { Day($0.at, calendar) }
        XCTAssertTrue(mornings.values.allSatisfy { $0.count == 1 }, "\(mornings.mapValues { $0.map(\.title) })")
    }

    func testWrittenTheDayBeforeItSaysItThatEvening() {
        var a = agenda(); a.addPlan("Bilbao", day(7), tasks: ["ir"])
        XCTAssertEqual(notices(a, at(6, 12)).first { $0.nudge?.task == "ir" }?.at, at(6, 20))
    }

    func testWhatHasNoDayComesBackOnSundays() {
        let a = agenda(), sundays = notices(a, at(4, 12)).filter { $0.nudge != nil }
        XCTAssertEqual(sundays.map { Day($0.at, calendar) }, [day(10), day(17)]); XCTAssertEqual(Set(sundays.map(\.title)).count, 2)
    }

    @MainActor func testItGoesToTheMacWholeAndComesBack() {
        let old = agenda(); var new = old; let id = new.addPlan("Bilbao", day(7), tasks: ["ir", "dormir"]), seen = SyncPicture(days: SyncSpan(start: at(2, 0), end: at(16, 0)))
        let ops = Connection.ops(from: old, to: new, seen: seen, now: at(2, 20), calendar)
        guard ops.count == 1, case let .setPlan(nil, made?) = ops[0] else { return XCTFail("\(ops)") }
        XCTAssertEqual(made.id, id); XCTAssertEqual(made.due.day, "2027-01-07"); XCTAssertEqual(made.tasks?.map(\.title), ["Cómo ir", "Si me quedo a dormir"])
        // With a new task inside, both in one order.
        var more = new; more.tasks.append(TaskEntry(id: "maleta", title: "Hacer la maleta")); more.put("maleta", in: id)
        XCTAssertEqual(Connection.orders(Connection.ops(from: new, to: more, seen: seen, now: at(2, 20), calendar), from: new, to: more).count, 1)
        // The Mac's picture, also of one far away.
        var picture = seen; picture.tasks = [SyncTask(id: "ir", title: "Cómo ir")]; picture.reminders = [made]
        picture.further = [SyncReminder(id: "event:boda", title: "Boda", due: SyncDue(day: "2027-06-05"), until: "2027-06-06", tasks: [SyncBlockTask(id: "traje", title: "Traje", done: true)])]
        let back = Connection.agenda(picture, over: new, now: at(2, 20), calendar)
        XCTAssertEqual(back.plans(from: day(2)).map(\.title), ["Bilbao", "Boda"]); XCTAssertEqual(back.plan("event:boda")?.last, Day(year: 2027, month: 6, day: 6)); XCTAssertEqual(back.task("traje")?.done, true)
        XCTAssertTrue(Connection.ops(from: back, to: back, seen: picture, now: at(2, 20), calendar).isEmpty)
        var gone = back; gone.removePlan("event:boda")
        guard case .setPlan(_?, nil)? = Connection.ops(from: back, to: gone, seen: picture, now: at(2, 20), calendar).first else { return XCTFail() }
        var undone = gone; AgendaUndo(before: back, after: gone).apply(to: &undone); XCTAssertEqual(undone.plan("event:boda"), back.plan("event:boda"))
    }

    /// «Tengo que pensar lo de Bilbao…»: kept as he says it, and then each thing in its place.
    func testSaidWhole() {
        struct Plain: CaptureReading { func read(_ text: String, now: Date, calendar: Calendar, projects: [String]) -> Understanding { Understanding(title: text, project: "", target: .list(nil), parts: []) } }
        let now = at(2, 20), line = "Tengo que pensar lo de Bilbao, me voy el 7 a la cena de las 21:00, y no sé cómo ir ni dónde me quedo"
        CaptureLines.whole = { $0.count > 60 }; defer { CaptureLines.whole = { _ in false } }
        var a = agenda(), session = CaptureSession(line + "\n"); session.write(to: &a, finished: false, with: Plain(), now: now, calendar)
        XCTAssertEqual(session.made.count, 1); XCTAssertEqual(a.task(session.made[0].id)?.title, line, "whole, and in the list before anybody reads it")
        let raw = a, sense = CaptureSense(plans: [.init(name: "Bilbao", day: "2027-01-07")], events: [.init(title: "Cena en Getxo", day: "2027-01-07", time: "21:00", minutes: 120, plan: "Bilbao")],
                                          tasks: [.init(title: "Cómo ir", plan: "Bilbao"), .init(title: "Dónde me quedo", plan: "Bilbao")])
        let id = session.made[0].id, result = a.apply(sense, insteadOf: id, line, now: now, calendar); session.understood(id, result)
        XCTAssertNil(a.task(id)); XCTAssertEqual(a.plans(from: day(2)).map(\.title), ["Bilbao"]); XCTAssertEqual(a.pending(a.plans(from: day(2))[0], at: now).map(\.title), ["Cómo ir", "Dónde me quedo"])
        XCTAssertEqual(a.blocks(on: day(7), calendar).map(\.title), ["Cena en Getxo"]); XCTAssertEqual(a.blocks[0].end, at(7, 23)); XCTAssertEqual(result?.said, "Bilbao, 3 cosas")
        // Written on, what it became stays; taken out, all of it goes.
        session.text += "Pan\n"; session.write(to: &a, finished: false, with: Plain(), now: now, calendar); XCTAssertEqual(a.plans(from: day(2)).count, 1)
        session.remove(session.made[0]); session.write(to: &a, finished: false, with: Plain(), now: now, calendar)
        XCTAssertTrue(a.plans(from: day(2)).isEmpty); XCTAssertTrue(a.blocks.isEmpty); XCTAssertEqual(Set(a.tasks.map(\.title)), Set(agenda().tasks.map(\.title) + ["Pan"]))
        // Changed by him before it was read: his stays. For one that is there, inside it.
        var other = raw; other.rename(id, "Otra cosa"); XCTAssertNil(other.apply(sense, insteadOf: id, line, now: now, calendar)); XCTAssertEqual(other.task(id)?.title, "Otra cosa")
        var more = raw; let bilbao = more.addPlan("Bilbao", day(7)); _ = more.apply(CaptureSense(plans: [.init(name: "bilbao", day: "2027-01-08")], tasks: [.init(title: "El cargador", plan: "Bilbao")]), insteadOf: id, line, now: now, calendar)
        XCTAssertEqual(more.plans(from: day(2)).count, 1); XCTAssertEqual(more.plan(bilbao)?.day, day(8)); XCTAssertEqual(more.plan(bilbao)?.tasks?.count, 1)
    }
}
