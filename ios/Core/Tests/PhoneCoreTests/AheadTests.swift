import SyncDomain
import XCTest
@testable import PhoneCore

/// What is said before it comes, while something can still be done.
@MainActor final class AheadTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    override func setUp() async throws { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")! }
    private func day(_ text: String) -> Day { Day(text)! }
    private func at(_ text: String, _ h: Double = 8) -> Date { day(text).at(minutes: Int(h * 60), calendar) }
    private func yearly(_ title: String, _ text: String) -> Reminder { Reminder(id: title, title: title, day: day(text), yearly: true) }
    private func event(_ title: String, _ text: String, yearly: Bool = false) -> Reminder { Reminder(id: "event:" + title, title: title, day: day(text), yearly: yearly) }
    private func agenda(_ tasks: [(String, String)] = [], _ dates: [Reminder] = []) -> Agenda { var a = Agenda(tasks: tasks.map { TaskEntry(id: $0.0, title: $0.0, due: day($0.1)) }); a.further = dates; return a }
    private func quiet(_ a: Agenda) -> Agenda { var a = a; a.answers = ["reyes": .never, "san-valentin": .never, "navidad": .never, "dia-del-padre": .never, "dia-de-la-madre": .never]; return a }

    /// One notice given: the morning, its words and its buttons.
    private struct Given: Equatable { var day: String, title: String, body: String, buttons: [String] }
    /// He lives from one day to the other, with the app looking every morning before nine. `press`: what he does with each one.
    private func live(_ start: Agenda, from: String, to: String, said: inout [String: Day], change: (inout Agenda, Day) -> Void = { _, _ in }, press: (PlannedNotice) -> AheadButton? = { _ in nil }) -> (given: [Given], end: Agenda) {
        var a = start, all: [Given] = [], today = day(from)
        while today <= day(to) {
            change(&a, today)
            let now = today.at(minutes: 480, calendar), plan = NoticePlan.make(a, now: now, calendar, said: said)
            said = said.filter { $0.value < today }.merging(plan.flatMap { n in n.saying.map { ($0, Day(n.at, calendar)) } }) { a, _ in a }
            for n in plan where Day(n.at, calendar) == today && (n.ahead != nil || n.things.contains { $0.id.hasPrefix(AheadPlan.prefix) }) {
                all.append(Given(day: "\(today)", title: n.title, body: n.body, buttons: AheadPlan.groups.first { $0.id == n.buttons }?.buttons.map(\.1) ?? []))
                if let offer = n.ahead, let button = press(n) { a.answer(offer, button, now: today.at(minutes: 545, calendar), calendar) }
            }
            today = today.adding(1, calendar)
        }
        return (all, a)
    }
    private func live(_ start: Agenda, from: String, to: String, press: (PlannedNotice) -> AheadButton? = { _ in nil }) -> [Given] { var said: [String: Day] = [:]; return live(start, from: from, to: to, said: &said, press: press).given }

    /// The words of a whole year, each on its morning.
    func testAYear() {
        let own = agenda([("El DNI caduca en marzo", "2027-03-01"), ("El seguro del coche se renueva", "2027-09-15"), ("Pagar la luz", "2027-05-03")],
                         [yearly("Cumpleaños de Marta", "1990-05-03"), event("Viaje a Lisboa", "2027-07-09"), yearly("Aniversario de Ana y Luis", "2015-10-16")])
        let given = live(own, from: "2027-01-01", to: "2027-12-31") { n in n.title == "Marta cumple el lunes 3 de mayo" ? .later : n.title.hasPrefix("El DNI") ? .done : nil }
        let usual = ["Ya está", "Más tarde"], asked = ["Solo avisar", "No, nunca"]
        XCTAssertEqual(given.filter { $0.day != "2027-01-01" }, [
            Given(day: "2027-01-04", title: "El DNI caduca en marzo", body: "Ya se puede renovar. Pide la cita con tiempo.", buttons: ["Apuntar la cita"] + usual),
            Given(day: "2027-02-04", title: "San Valentín es el domingo 14", body: "Quedan 10 días. ¿Te aviso cada año?", buttons: ["Apuntar un plan"] + asked),
            Given(day: "2027-03-09", title: "El Día del Padre es el viernes 19", body: "Quedan 10 días. ¿Te aviso cada año?", buttons: ["Apuntar el regalo"] + asked),
            Given(day: "2027-04-22", title: "El Día de la Madre es el domingo 2 de mayo", body: "Quedan 10 días. ¿Te aviso cada año?", buttons: ["Apuntar el regalo"] + asked),
            Given(day: "2027-04-23", title: "Marta cumple el lunes 3 de mayo", body: "Quedan 10 días: da tiempo a que llegue un regalo.", buttons: ["Apuntar el regalo"] + usual),
            Given(day: "2027-04-29", title: "Marta cumple el lunes", body: "Te queda el fin de semana para el regalo.", buttons: ["Apuntar el regalo", "Ya está"]),
            Given(day: "2027-06-25", title: "Viaje a Lisboa en 2 semanas", body: "Sales el viernes 9 de julio. Revisa reservas y documentación.", buttons: ["Apuntar qué falta"] + usual),
            Given(day: "2027-07-30", title: "El seguro del coche se renueva el 15 de septiembre", body: "Si quieres cambiarte, avisa antes del 15 de agosto.", buttons: ["Apuntar comparar seguros"] + usual),
            Given(day: "2027-10-06", title: "Aniversario de Ana y Luis el sábado 16", body: "Quedan 10 días para un detalle.", buttons: ["Apuntar el regalo"] + usual),
            Given(day: "2027-11-27", title: "Navidad es en 4 semanas", body: "Lo que pidas ahora llega con margen. ¿Te aviso cada año?", buttons: ["Apuntar los regalos"] + asked),
            Given(day: "2027-12-16", title: "Los Reyes son en 3 semanas", body: "Lo que pidas ahora llega con margen. ¿Te aviso cada año?", buttons: ["Apuntar los regalos"] + asked)])
        // The day itself, with the rest of it.
        let morning = NoticePlan.make({ var a = own; a.reminders = own.further!; return a }(), now: at("2027-05-03"), calendar).first
        XCTAssertEqual(morning?.title, "Hoy: 2 cosas"); XCTAssertEqual(morning?.body, "Cumpleaños de Marta\nPagar la luz"); XCTAssertEqual(morning?.buttons, "")
    }
    /// Put in when its time had already begun: the next morning, with the days there are; and nothing when it is too late to do anything.
    func testBegunLateItComesTheNextMorning() {
        XCTAssertEqual(live(agenda(), from: "2026-12-24", to: "2027-01-20"), [Given(day: "2026-12-24", title: "Los Reyes son en 13 días", body: "Quedan 13 días para los regalos. ¿Te aviso cada año?", buttons: ["Apuntar los regalos", "Solo avisar", "No, nunca"])])
        let night = NoticePlan.make(agenda(), now: at("2026-12-24", 23), calendar).filter { $0.ahead != nil }; XCTAssertEqual(night.map { "\(Day($0.at, calendar)) \($0.title)" }.first, "2026-12-25 Los Reyes son en 12 días")
        XCTAssertEqual(live(agenda(), from: "2027-01-05", to: "2027-01-10"), [], "tomorrow: there is nothing left to do")
        let soon = quiet(agenda([], [yearly("Cumpleaños de Marta", "1990-05-03")])); XCTAssertEqual(live(soon, from: "2027-05-01", to: "2027-05-09").map(\.title), ["Marta cumple el lunes"]); XCTAssertEqual(live(soon, from: "2027-05-02", to: "2027-05-09"), [])
    }
    /// «No, nunca» is for good, «Solo avisar» is for every year, and two years without an answer are a no.
    func testTheOnesThatEverybodyKnowsAskOnce() {
        func years(_ press: @escaping (PlannedNotice) -> AheadButton?) -> [String] { live(agenda(), from: "2027-01-10", to: "2030-12-31", press: press).filter { $0.title.hasPrefix("San") }.map { String($0.day.prefix(4)) + " " + $0.buttons.last! } }
        XCTAssertEqual(years { _ in .never }, ["2027 No, nunca"]); XCTAssertEqual(years { _ in nil }, ["2027 No, nunca", "2028 No, nunca"])
        XCTAssertEqual(years { n in n.buttons.hasSuffix("pregunta") ? .tell : .done }, ["2027 No, nunca", "2028 Más tarde", "2029 Más tarde", "2030 Más tarde"])
        // And the day itself, only of the ones he said yes to.
        for (answer, said) in [(AheadAnswer.yes, ["Hoy es San Valentín"]), (.never, []), (nil, [])] as [(AheadAnswer?, [String])] {
            var a = agenda(); a.answers = answer.map { ["san-valentin": $0] }; XCTAssertEqual(NoticePlan.make(a, now: at("2027-02-14"), calendar).filter { Day($0.at, calendar) == day("2027-02-14") }.map(\.title), said)
        }
        // Begun again from nothing and without the Mac's day, nobody asks: he may have answered already.
        var bare = Agenda(); bare.alone = true; XCTAssertEqual(live(bare, from: "2027-01-10", to: "2027-03-01"), [])
    }
    /// Two in any seven days, and the ones that do not fit come before, never after: first what costs money, then people.
    func testNeverMoreThanTwoAWeek() {
        let people = ["Ana", "Luis", "Marta", "Pablo", "Sara"].map { yearly("Cumpleaños de \($0)", "1990-05-20") }, a = quiet(agenda([("El pasaporte caduca", "2027-07-05")], people)), given = live(a, from: "2027-03-01", to: "2027-06-01"), days = given.map { day($0.day) }
        XCTAssertEqual(given.count, 6); XCTAssertEqual(Set(days).count, 6, "each on its own morning")
        for d in days { XCTAssertLessThanOrEqual(days.count { $0 >= d && $0 < d.adding(7, calendar) }, 2, "\(d)") }
        XCTAssertTrue(given.contains { $0.day == "2027-05-10" && $0.title.contains("pasaporte") }); XCTAssertTrue(days.allSatisfy { $0 <= day("2027-05-10") })
    }
    /// A morning that already has its notice: one of the three before; with none free, a line of that one, that is one notice all the same.
    func testItLooksForAMorningOfItsOwn() {
        let marta = [yearly("Cumpleaños de Marta", "1990-05-20")]
        XCTAssertEqual(live(quiet(agenda([("Pagar la luz", "2027-05-10")], marta)), from: "2027-05-01", to: "2027-05-19").map(\.day), ["2027-05-09"])
        let full = live(quiet(agenda((7...10).map { ("Tarea \($0)", String(format: "2027-05-%02d", $0)) }, marta)), from: "2027-05-01", to: "2027-05-19")
        XCTAssertEqual(full, [Given(day: "2027-05-10", title: "Hoy: 2 cosas", body: "Tarea 10\nMarta cumple el jueves 20", buttons: [])])
    }
    /// Papers are for a working day, and an insurance is said before the month it takes to leave it.
    func testOnAWorkingDay() {
        for (title, date) in [("El DNI caduca", "2027-03-20"), ("El seguro de casa vence", "2027-08-01"), ("La ITV caduca", "2027-11-21")] {
            let given = live(quiet(agenda([(title, date)])), from: "2027-01-01", to: "2027-12-01"); XCTAssertEqual(given.count, 1); XCTAssertLessThan(day(given[0].day).weekday(calendar), 6, title)
        }
        XCTAssertEqual(live(quiet(agenda([("El seguro de vida se renueva", "2027-09-15")])), from: "2027-07-01", to: "2027-09-01").map(\.body), ["Mira si te compensa seguir."])
    }
    /// What he has already written down, or put in a day, is not asked.
    func testWhatIsAlreadyWrittenDownCounts() {
        let marta = [yearly("Cumpleaños de Marta", "1990-05-20")], dni = ("El DNI caduca", "2027-07-05")
        func given(_ change: (inout Agenda) -> Void) -> [String] { var a = quiet(agenda([dni], marta)); change(&a); return live(a, from: "2027-05-01", to: "2027-05-19").map(\.title) }
        XCTAssertEqual(given { _ in }, ["Marta cumple el jueves 20", "El DNI caduca el 5 de julio"], "the same morning: the papers keep it")
        XCTAssertEqual(given { $0.tasks.append(TaskEntry(title: "Mirar el regalo de Marta")) }, ["El DNI caduca el 5 de julio"]); XCTAssertEqual(given { $0.tasks.append(TaskEntry(title: "Llamar a Marta")) }.count, 2, "another matter")
        XCTAssertEqual(given { $0.blocks.append(Block(title: "Cita DNI", start: self.at("2027-05-12", 10), end: self.at("2027-05-12", 11), isEvent: true)) }, ["Marta cumple el jueves 20"])
        XCTAssertEqual(given { $0.complete("El DNI caduca", true) }, ["Marta cumple el jueves 20"])
    }
    /// Two dates of the same sort do not keep each other quiet, nor does what is written for one of them.
    func testTwoOfTheSameSortAreTwo() {
        let car = ("El seguro del coche se renueva", "2027-09-15"), home = ("El seguro de casa vence", "2027-09-20"), gym = ("La suscripción del gimnasio se renueva", "2027-09-01")
        func given(_ tasks: [(String, String)], _ more: [String] = []) -> [String] { var a = quiet(agenda(tasks)); a.tasks += more.map { TaskEntry(title: $0) }; return live(a, from: "2027-06-01", to: "2027-10-01").map(\.title) }
        XCTAssertEqual(given([car, home]).count, 2); XCTAssertEqual(given([car, home], ["Comparar seguros (coche)"]), ["El seguro de casa vence el 20 de septiembre"])
        XCTAssertEqual(given([gym], ["Pagar la luz", "Ir al gimnasio"]).count, 1); XCTAssertEqual(given([("El DNI de Luis caduca", "2027-09-15"), ("El DNI de Ana caduca", "2027-09-20")], ["Cita del DNI de Ana"]), ["El DNI de Luis caduca el 15 de septiembre"])
        for (written, count) in [("Quedar con Luis", 1), ("Reunión con Ana", 1), ("Reservar hotel en Lisboa", 0)] { var a = quiet(agenda([], [event("Viaje a Lisboa con Ana", "2027-07-09")])); a.tasks = [TaskEntry(title: written)]; XCTAssertEqual(live(a, from: "2027-06-01", to: "2027-07-08").count, count, written) }
        var july = quiet(agenda([], [yearly("Cumpleaños de Julio", "1990-09-15")])); july.tasks = [TaskEntry(title: "Comprar el regalo de Marta")]; XCTAssertEqual(live(july, from: "2027-08-20", to: "2027-09-14").map(\.title), ["Julio cumple el miércoles 15"])
        let family = quiet(agenda([], [yearly("Cumpleaños de mi madre", "1960-09-15"), yearly("Cumpleaños de mi padre", "1960-09-25")])); var a = family; a.tasks = [TaskEntry(title: "Regalo de mi madre")]
        XCTAssertEqual(live(a, from: "2027-08-20", to: "2027-09-20").map(\.title), ["Mi padre cumple el sábado 25"])
    }
    /// Google and Reminders say the same birthday: one before, and one that day.
    func testABirthdayInTwoCalendarsIsOne() {
        let both = [event("Cumpleaños de Marta Pérez", "2027-05-20", yearly: true), yearly("Cumpleaños de Marta", "1990-05-20")]; XCTAssertEqual(live(quiet(agenda([], both)), from: "2027-05-01", to: "2027-05-19").map(\.title), ["Marta cumple el jueves 20"])
        var a = quiet(agenda()); a.reminders = both; XCTAssertEqual(NoticePlan.make(a, now: at("2027-05-20"), calendar).first?.title, "Hoy cumple Marta")
    }
    func testWhatTheButtonsDo() {
        let start = quiet(agenda([("El DNI caduca", "2027-07-05")], [yearly("Cumpleaños de Marta", "1990-05-20")]))
        func press(_ title: String, _ button: AheadButton, _ when: String) -> Agenda { var a = start; let n = NoticePlan.make(a, now: at("2027-05-01"), calendar).first { $0.title.hasPrefix(title) }!; a.answer(n.ahead!, button, now: at(when, 10), calendar); return a }
        var a = press("Marta", .write, "2027-05-10"); XCTAssertEqual(a.tasks.first?.title, "Comprar el regalo de Marta"); XCTAssertEqual(a.tasks.first?.due, day("2027-05-16")); XCTAssertEqual(a.answers?["cumple-marta-2027-05-20"], .done)
        a = press("Marta", .write, "2027-05-18"); XCTAssertEqual(a.tasks.first?.due, day("2027-05-18"), "pressed late, never a day gone by")
        a = press("El DNI", .write, "2027-05-10"); XCTAssertEqual(a.tasks.first?.title, "Pedir cita: DNI"); XCTAssertEqual(a.task("El DNI caduca")?.done, false)
        a = press("El DNI", .done, "2027-05-10"); XCTAssertEqual(a.task("El DNI caduca")?.done, true); XCTAssertEqual(live(a, from: "2027-05-10", to: "2027-07-04").map(\.title), ["Marta cumple el jueves 20"])
        // What it writes down is not another date to hear of.
        for (title, wrote) in [("La suscripción del gimnasio se renueva", "Dar de baja (suscripción gimnasio)"), ("La garantía del móvil vence", "Resolver (garantía móvil)"), ("El seguro del coche se renueva", "Comparar seguros (coche)")] {
            var b = quiet(agenda([(title, "2027-09-15")])); let all = live(b, from: "2027-07-01", to: "2027-09-14") { _ in .write }; XCTAssertEqual(all.count, 1, title)
            b.answer(NoticePlan.make(b, now: at("2027-07-01"), calendar).first { $0.ahead != nil }!.ahead!, .write, now: at("2027-07-01"), calendar); XCTAssertEqual(b.tasks.first?.title, wrote)
        }
        // Another year it is said again.
        a = press("Marta", .done, "2027-05-10"); XCTAssertEqual(live(a, from: "2027-05-11", to: "2028-05-19").filter { $0.title.hasPrefix("Marta") }.map(\.day), ["2028-05-10"])
    }
    /// Given, it stays with the days that are left, quietly; answered, written down or over, it goes.
    func testGivenItStaysTrue() {
        var a = quiet(agenda([], [yearly("Cumpleaños de Marta", "1990-05-20")])); let given = NoticePlan.make(a, now: at("2027-05-10"), calendar)[0], said = ["cumple-marta-2027-05-20": day("2027-05-10")]
        func again(_ when: String) -> PlannedNotice? { NoticePlan.again(given.id, [], a, said: said, now: at(when, 12), calendar) }
        XCTAssertEqual(again("2027-05-10")?.body, given.body); XCTAssertEqual(again("2027-05-12")?.body, "Quedan 8 días: da tiempo a que llegue un regalo."); XCTAssertNil(again("2027-05-20"))
        a.answer(given.ahead!, .later, now: at("2027-05-10", 10), calendar); XCTAssertNil(again("2027-05-10")); a.answers?["cumple-marta-2027-05-20"] = nil; a.tasks.append(given.ahead!.write); XCTAssertNil(again("2027-05-10"))
        XCTAssertFalse(NoticePlan.make(quiet(agenda([], [yearly("Cumpleaños de Marta", "1990-05-20")])), now: at("2027-05-11"), calendar, said: said).contains { $0.ahead != nil }, "said once")
    }
    /// The first Sunday of May, whatever the first of May is.
    func testMothersDay() {
        for date in ["2026-05-03", "2027-05-02", "2028-05-07", "2033-05-01"] { XCTAssertEqual(agenda().ahead(from: day(String(date.prefix(4)) + "-02-01"), calendar).first { $0.kind == .mother }?.day, day(date)) }
        XCTAssertEqual(agenda().ahead(from: day("2027-05-03"), calendar).first { $0.kind == .mother }?.day, day("2028-05-07"), "gone by, the next year's")
    }
    /// Said once in «Apuntar», as he says it, it is told in time.
    func testWrittenOnce() {
        func written(_ text: String) -> [String] {
            var a = quiet(agenda()); a.capture(CaptureParserReader().read(text, now: at("2027-01-01"), calendar: calendar, projects: []), now: at("2027-01-01"), calendar)
            return live(a, from: "2027-01-02", to: "2027-12-01").map { $0.day + " " + $0.title }
        }
        XCTAssertEqual(written("El DNI caduca en marzo"), ["2027-01-04 El DNI caduca en marzo"]); XCTAssertEqual(written("el seguro del coche se renueva el 15 de septiembre"), ["2027-07-30 El seguro del coche se renueva el 15 de septiembre"])
        XCTAssertEqual(written("cumple de Marta el 3 de mayo"), ["2027-04-23 Marta cumple el lunes 3 de mayo"]); XCTAssertEqual(written("aniversario de Ana y Luis el 16 de octubre"), ["2027-10-06 Aniversario de Ana y Luis el sábado 16"])
    }
    /// The Mac keeps what he answered for a phone that begins again; to one that does not know of answers, nothing is sent.
    func testTheMacKeepsTheAnswers() {
        var old = agenda(), new = old; new.answers = ["reyes": .never, "cumple-marta-2027-05-03": .later(day("2027-04-23"))]
        var seen = SyncPicture(days: SyncSpan(start: at("2027-04-23", 0), end: at("2027-05-07", 0))); func ops() -> [SyncOp] { Connection.ops(from: old, to: new, seen: seen, now: at("2027-04-23")) }
        XCTAssertEqual(ops(), []); seen.answers = [:]; let sent = ops(); XCTAssertEqual(sent, [.note(key: "cumple-marta-2027-05-03", value: "luego 2027-04-23"), .note(key: "reyes", value: "nunca")])
        seen.answers = ["reyes": "nunca", "cumple-marta-2027-05-03": "luego 2027-04-23"]; old = new; XCTAssertEqual(ops(), [])
        XCTAssertEqual(Connection.agenda(seen, over: Agenda(), now: at("2027-04-23"), calendar).answers, new.answers)
        var mine = Agenda(); mine.answers = ["reyes": .yes]; XCTAssertEqual(Connection.agenda(seen, over: mine, now: at("2027-04-23"), calendar).answers?["reyes"], .yes, "the last thing he said here")
        XCTAssertEqual(Connection.orders(sent + [.completeTask(id: "x", done: true)], from: old, to: new).count, 3, "refused, another change does not take it along")
    }
    /// What is something to do is not a date that comes by itself.
    func testOnlyDates() {
        for title in ["Preparar el cumpleaños de Ana", "Renovar el DNI", "Regalo para Marta", "Seguro médico: llamar", "Vencer la pereza", "Viaje a Lisboa: reservar hotel"] { XCTAssertNil(Ahead.read(title, date: false), title) }
        XCTAssertNil(Ahead.read("¡Feliz cumpleaños!", date: true)); XCTAssertNil(Ahead.read("Festivo local", date: true)); XCTAssertEqual(Ahead.read("La carne caduca", date: false), .expiry); XCTAssertEqual(Ahead.read("El carné caduca", date: false), .papers("carné"))
        for (title, who) in [("Cumpleaños de Marta", "Marta"), ("cumple de Luis", "Luis"), ("El cumple de Ana", "Ana"), ("Marta cumple 30 años", "Marta"), ("Marta's birthday", "Marta"), ("CUMPLEANOS DE EVA", "EVA"), ("Cumpleaños Marta", "Marta"), ("🎂 Cumpleaños de Marta", "Marta")] { XCTAssertEqual(Ahead.read(title, date: true), .birthday(who), title) }
    }
    /// An exam has its hour: said with days to study, once, whoever says it, and not once he has given it time.
    func testAnExamWithItsHour() {
        func at4(_ title: String, _ text: String, own: Bool = false) -> Block { Block(id: title, title: title, project: "", start: at(text, 16), end: at(text, 18), isEvent: !own) }
        func said(_ blocks: [Block], _ tasks: [(String, String)] = []) -> [String] { var a = quiet(agenda(tasks)); a.blocks = blocks; return live(a, from: "2027-01-01", to: "2027-01-31").map { $0.day.suffix(2) + " " + $0.title } }
        let moda = at4("Examen de Historia de la Moda", "2027-01-15"), arte = at4("Examen de Historia del Arte", "2027-01-20"), both = ["05 Examen de Historia de la Moda el viernes 15", "10 Examen de Historia del Arte el miércoles 20"]
        var a = quiet(agenda()); a.blocks = [moda, at4("Examen médico", "2027-01-20"), at4("Clase de Danza", "2027-01-12"), at4("Vuelo a Lisboa", "2027-01-26")]
        XCTAssertEqual(live(a, from: "2027-01-01", to: "2027-01-31"), [Given(day: "2027-01-05", title: "Examen de Historia de la Moda el viernes 15", body: "Quedan 10 días para repasar.", buttons: ["Apuntar el repaso", "Ya está", "Más tarde"])])
        let row = a.asking(now: at("2027-01-05"), calendar)[0]; XCTAssertEqual(row.button, "Apuntar el repaso"); a.answer(row.offer, .write, now: at("2027-01-05"), calendar)
        XCTAssertEqual(a.tasks.map { "\($0.title) \($0.due!)" }, ["Repasar para el examen de Historia de la Moda 2027-01-08"]); XCTAssertEqual(a.asking(now: at("2027-01-05"), calendar), [])
        // The one it is for, and no other.
        XCTAssertEqual(said([moda, arte]), both); XCTAssertEqual(said([moda, arte], [(a.tasks[0].title, "2027-01-08")]), [both[1]]); XCTAssertEqual(said([moda, arte, at4("Estudiar Arte", "2027-01-09", own: true)]), [both[0]])
        XCTAssertEqual(said([moda, arte, at4("Estudiar Historia", "2027-01-09", own: true)]), both, "it could be either"); XCTAssertEqual(said([moda, at4("Estudiar Historia", "2027-01-09", own: true)]), [])
        XCTAssertEqual(said([moda, at4("Examen de Historia", "2027-01-20"), at4("Estudiar Historia", "2027-01-09", own: true)]), both.map { $0.replacingOccurrences(of: " del Arte", with: "") })
        XCTAssertEqual(said([at4("Examen final", "2027-01-15")], [("Preparar la cena", "2027-01-08")]).count, 1); XCTAssertEqual(said([at4("Examen final", "2027-01-15")], [("Repasar para el examen final", "2027-01-08")]), [])
        // The calendar's, his own task and its two parts are one; so is it with its room put in later.
        XCTAssertEqual(said([at4("Examen de Danza", "2027-01-15"), at4("Examen de Danza (parte 2)", "2027-01-15")], [("Examen Danza", "2027-01-15")]), ["05 Examen de Danza el viernes 15"])
        var told: [String: Day] = [:], room = quiet(agenda()); room.blocks = [at4("Examen de Danza", "2027-01-15")]; XCTAssertEqual(live(room, from: "2027-01-01", to: "2027-01-06", said: &told).given.count, 1)
        room.blocks = [at4("Examen de Danza (aula 3)", "2027-01-15")]; XCTAssertEqual(live(room, from: "2027-01-07", to: "2027-01-14", said: &told).given, [])
        // Written here with its hour, or as a task with its day, the same; people go first.
        XCTAssertEqual(said([at4("Parcial de Danza", "2027-01-15", own: true)]).count, 1); XCTAssertEqual(said([], [("Parcial de Danza", "2027-01-15")]).count, 1)
        // An hour put to its task is the time he gives it, not another exam; also when the calendar says the exam too.
        var given = quiet(agenda([("Examen de Danza", "2027-01-15")])); var hour = at4("Examen de Danza", "2027-01-09", own: true); hour.id = "hora"; hour.tasks = ["Examen de Danza"]; given.blocks = [hour]
        XCTAssertEqual(live(given, from: "2027-01-01", to: "2027-01-31"), []); given.blocks.append(at4("Examen de Danza", "2027-01-15")); XCTAssertEqual(live(given, from: "2027-01-01", to: "2027-01-31"), [])
        XCTAssertEqual(said([at4("Examen práctico de Danza", "2027-01-15"), at4("Examen práctico de Dibujo", "2027-01-15")]).count, 2); XCTAssertEqual(said([at4("Examen oral de Inglés", "2027-01-15")], [("Examen de Inglés", "2027-01-15")]).count, 1)
        for title in ["Repasar para el examen", "Examen de Danza: estudiar tema 3", "Examen de Danza: notas", "Examen", "Pago parcial"] { XCTAssertNil(Ahead.read(title, date: false), title) }
    }
    /// `CodingKeys` leaves out the contacts, and only them.
    func testEverythingButTheContactsIsKept() { XCTAssertEqual(Set(Mirror(reflecting: Agenda()).children.compactMap(\.label)).subtracting(["people"]), Set(Agenda.CodingKeys.allCases.map(\.stringValue))) }
    /// His contacts': the ones nobody else says, after what he wrote himself, and two a week with all the rest.
    func testContacts() {
        func people(_ list: [(String, Int, Int)], _ when: String) -> [Reminder] { Person.reminders(list.map { Person(id: $0.0, name: $0.0, month: $0.1, day: $0.2) }, now: at(when), calendar) }
        func said(_ start: Agenda, _ list: [(String, Int, Int)], from: String = "2027-01-01", to: String = "2027-01-31") -> [String] { var told: [String: Day] = [:]; return live(start, from: from, to: to, said: &told, change: { $0.people = people(list, "\($1)") }).given.map { $0.day.suffix(2) + " " + $0.title } }
        XCTAssertEqual(said(quiet(agenda()), [("Marta Ruiz", 1, 20)]), ["10 Marta Ruiz cumple el miércoles 20"])
        // The same person and day, from Google or written by him; another person that day, or the same name another day, is another.
        XCTAssertEqual(said(quiet(agenda([], [yearly("Cumpleaños de Marta", "1990-01-20")])), [("Marta Ruiz", 1, 20)]), ["10 Marta cumple el miércoles 20"]); XCTAssertEqual(said(quiet(agenda([], [event("Marta Ruiz's birthday", "2027-01-20", yearly: true)])), [("Marta", 1, 20)]).count, 1)
        XCTAssertEqual(said(quiet(agenda([], [yearly("Cumpleaños de Ana Ruiz", "1990-01-20")])), [("Marta Ruiz", 1, 20)]).count, 2); XCTAssertEqual(said(quiet(agenda([], [yearly("Cumpleaños de Marta", "1990-01-25")])), [("Marta Ruiz", 1, 20)]).count, 2)
        // A crowd of them does not take the place of his own.
        let crowd = (14...22).map { ("Persona \($0)", 1, $0) }, own = quiet(agenda([("El DNI caduca", "2027-03-01")], [yearly("Cumpleaños de Ana", "1990-01-21")])), given = said(own, crowd)
        XCTAssertTrue(given.contains("11 Ana cumple el jueves 21"), "\(given)"); XCTAssertTrue(given.contains("04 El DNI caduca el 1 de marzo"), "\(given)")
        let days = given.map { Int($0.prefix(2))! }; for d in 1...25 { XCTAssertLessThanOrEqual(days.count { $0 >= d && $0 < d + 7 }, 2) }
        // On the list: the present while there is time, and that day; the 29th of February too.
        var a = quiet(agenda()); a.people = people([("Marta Ruiz", 1, 20)], "2027-01-12"); XCTAssertEqual(a.front(now: at("2027-01-12"), calendar).rows.count, 1); XCTAssertEqual(a.front(now: at("2027-01-09"), calendar).rows, [])
        guard case let .date(r, _)? = a.front(now: at("2027-01-20"), calendar).rows.first else { return XCTFail() }; XCTAssertTrue(r.isEvent, "it is not taken away from here"); XCTAssertEqual(a.front(now: at("2027-01-20"), calendar).rows.count, 1)
        XCTAssertEqual(people([("Eva", 2, 29)], "2027-02-01").first?.next(from: day("2027-02-01"), calendar), day("2027-02-28")); XCTAssertEqual(people([("Eva", 7, 1), (" ", 1, 5), ("Leo", 13, 1)], "2027-01-01"), [], "far, without a name, or no day")
    }
    /// Said or answered as a contact, and then the calendar brings it too: it is the same one. Two cards of one person, too.
    func testAContactThatTheCalendarBringsLater() {
        func people(_ a: inout Agenda, _ today: Day, _ names: [String] = ["Marta Ruiz"]) { a.people = Person.reminders(names.map { Person(id: $0, name: $0, month: 1, day: 20) }, now: at("\(today)"), calendar) }
        for (press, titles) in [(nil, ["10 Marta Ruiz cumple el miércoles 20"]), (.done, ["10 Marta Ruiz cumple el miércoles 20"]), (.later, ["10 Marta Ruiz cumple el miércoles 20", "16 Marta cumple el miércoles"])] as [(AheadButton?, [String])] {
            var told: [String: Day] = [:]; let given = live(quiet(agenda()), from: "2027-01-01", to: "2027-01-19", said: &told, change: { a, today in people(&a, today); if today >= self.day("2027-01-12") { a.further = [self.yearly("Cumpleaños de Marta", "1990-01-20")] } }, press: { _ in press }).given
            XCTAssertEqual(given.map { $0.day.suffix(2) + " " + $0.title }, titles, "\(String(describing: press))")
        }
        var told: [String: Day] = [:]; XCTAssertEqual(live(quiet(agenda()), from: "2027-01-01", to: "2027-01-19", said: &told, change: { people(&$0, $1, ["Marta", "Marta Ruiz", "Ana Ruiz"]) }).given.map(\.title).sorted(), ["Ana Ruiz cumple el miércoles 20", "Marta Ruiz cumple el miércoles 20"])
        // San Valentín has its place, however many there are.
        told = [:]; var crowd = agenda(); XCTAssertTrue(live(crowd, from: "2027-01-20", to: "2027-02-13", said: &told, change: { a, today in a.people = Person.reminders((1...28).map { Person(id: "p\($0)", name: "Persona \($0)", month: 2, day: $0) }, now: self.at("\(today)"), self.calendar) }).given.contains { ($0.title + $0.body).contains("San Valentín es el domingo 14") }, "with a birthday every morning it goes with that day's")
        // Its own notice of three days before is not for one that everybody knows.
        crowd = agenda(); crowd.reminders = [event("Día de la Madre", "2027-05-02"), event("Festivo local", "2027-05-03")]; XCTAssertEqual(NoticePlan.make(crowd, now: at("2027-04-25"), calendar).filter { $0.title.contains("en 3 días") }.map(\.title), ["Festivo local, en 3 días"])
    }
    /// What everybody knows is worked out here, without the Mac's dates; if the calendar says it that day, once.
    func testKnownDatesWithoutTheMac() {
        var a = Agenda(); XCTAssertEqual(live(a, from: "2027-02-01", to: "2027-02-20").map(\.title), ["San Valentín es el domingo 14"]); a.alone = true; XCTAssertEqual(live(a, from: "2027-02-01", to: "2027-02-20"), [], "with nothing known yet, nobody asks")
        func that(_ known: String, _ text: String, _ said: String?) -> String? { var a = Agenda(); a.answers = [known: .yes]; a.reminders = said.map { [event($0, text)] } ?? []; let n = NoticePlan.make(a, now: at(text, 7), calendar).first { Day($0.at, calendar) == day(text) }; return n.map { $0.title + ($0.body.isEmpty ? "" : ": " + $0.body) } }
        XCTAssertEqual(that("dia-de-la-madre", "2027-05-02", nil), "Hoy es el Día de la Madre"); XCTAssertEqual(that("dia-de-la-madre", "2027-05-02", "Día de la Madre"), "Día de la Madre"); XCTAssertEqual(that("reyes", "2027-01-06", "Epifanía del Señor"), "Epifanía del Señor")
        XCTAssertEqual(that("navidad", "2027-12-25", "Festivo local"), "Hoy: 2 cosas: Festivo local\nNavidad")
    }
    /// Every notice finds its buttons: iOS shows none of a group it does not know.
    func testEveryGroupIsKnown() {
        let ids = AheadPlan.groups.map(\.id); XCTAssertEqual(Set(ids).count, ids.count)
        for kind in Ahead.Kind.examples + [.anniversary, .inspection, .christmas, .mother] { for last in [false, true] { let one = Ahead(kind: kind, title: "X", day: day("2027-05-20")); XCTAssertTrue(ids.contains(AheadPlan.notice(one, key: one.key, last: last, on: day("2027-05-10"), agenda(), calendar).buttons)) } }
        for group in AheadPlan.groups { XCTAssertTrue((2...3).contains(group.buttons.count)) }
    }
    /// For the list: the words of the notice, from the day it can be done until it is, or the day comes. A list does not ask about San Valentín.
    func testWhatAsksForSomethingNow() {
        var a = agenda([("El DNI caduca", "2027-04-20")], [yearly("Cumpleaños de Marta", "1990-02-15"), yearly("Cumpleaños de Luis", "1990-03-15")]); func rows(_ when: String) -> [String] { a.asking(now: at(when, 12), calendar).map { $0.title + " · " + $0.button } }
        XCTAssertEqual(rows("2027-02-04"), []); XCTAssertEqual(rows("2027-02-05"), ["Marta cumple el lunes 15 · Apuntar el regalo"]); XCTAssertEqual(rows("2027-02-15"), [], "that day it is of today")
        a.answers = ["san-valentin": .yes]; XCTAssertEqual(rows("2027-02-10"), ["San Valentín es el domingo · Apuntar un plan", "Marta cumple el lunes · Apuntar el regalo"])
        a.answer(a.asking(now: at("2027-02-10"), calendar)[1].offer, .write, now: at("2027-02-10"), calendar); XCTAssertEqual(rows("2027-02-10"), ["San Valentín es el domingo · Apuntar un plan"]); XCTAssertEqual(a.tasks.first?.title, "Comprar el regalo de Marta")
        XCTAssertEqual(rows("2027-03-01"), ["El DNI caduca el 20 de abril · Apuntar la cita"])
    }
    /// An answer is his: the Mac's photo does not take it away, nor the file that began again.
    func testTheAnswersStay() {
        var mine = agenda(); mine.answers = ["reyes": .never]
        let picture = SyncPicture(days: SyncSpan(start: at("2026-12-24", 0), end: at("2027-01-07", 0)), further: [SyncReminder(id: "m", title: "Cumpleaños de Marta", due: SyncDue(day: "2027-02-20"), yearly: true)])
        let new = Connection.agenda(picture, over: mine, now: at("2026-12-24"), calendar); XCTAssertEqual(new.answers, ["reyes": .never]); XCTAssertEqual(new.further?.map(\.title), ["Cumpleaños de Marta"]); XCTAssertEqual(new.reminders, [], "it is not shown yet")
    }
    /// The list begins with what is now and with what can still be done, three at most, and nothing twice.
    func testFront() {
        var a = quiet(agenda([("El DNI caduca", "2026-12-30")], []))
        a.reminders = [yearly("Cumpleaños de Marta", "1990-12-27"), yearly("Cumpleaños de Miguel", "1991-12-21"), Reminder(id: "gas", title: "Revisión del gas", day: day("2026-12-20")), yearly("Cumpleaños de Ana", "1992-03-02")]
        func front(_ a: Agenda, _ text: String) -> [String] { a.front(now: at(text), calendar).rows.map { switch $0 { case let .date(r, _): r.title; case let .asks(row): row.button } } }
        XCTAssertEqual(front(a, "2026-12-21"), ["Revisión del gas", "Cumpleaños de Miguel", "Apuntar el regalo"], "late, today, and what can be done")
        func later(_ a: Agenda, _ text: String) -> [String] { a.front(now: at(text), calendar).later.compactMap { if case let .date(r, _) = $0 { r.title } else { nil } } }
        XCTAssertEqual(later(a, "2026-12-21"), ["Cumpleaños de Ana"], "Marta is already above"); XCTAssertEqual(a.front(now: at("2026-12-21"), calendar).tasks, [], "the paper did not fit: it is still in the list")
        // Three that are over take it all: she is not lost for it.
        var full = a; full.reminders.append(Reminder(id: "luz", title: "Pagar la luz", day: day("2026-12-19"))); XCTAssertEqual(later(full, "2026-12-21"), ["Cumpleaños de Marta", "Cumpleaños de Ana"])
        // Any kind that asks is there once, whatever it comes from.
        var trip = quiet(agenda([("El DNI caduca", "2026-12-30")])); trip.reminders = [event("Viaje a Lisboa", "2026-12-29")]
        XCTAssertEqual(front(trip, "2026-12-21"), ["Apuntar qué falta", "Apuntar la cita"]); XCTAssertEqual(later(trip, "2026-12-21"), []); XCTAssertEqual(trip.front(now: at("2026-12-21"), calendar).tasks, ["El DNI caduca"])
        // Answered from here, it is not asked again: it comes back as a date, three days before.
        guard case let .asks(row)? = a.front(now: at("2026-12-21"), calendar).rows.last else { return XCTFail() }
        let before = a; a.answer(row.offer, .write, now: at("2026-12-21"), calendar)
        var back = a; AgendaUndo(before: before, after: a).apply(to: &back, now: at("2026-12-21")); XCTAssertEqual(front(back, "2026-12-21").last, "Apuntar el regalo", "undone, it asks again"); XCTAssertEqual(back.tasks.map(\.title), before.tasks.map(\.title))
        a.reminders.removeAll { $0.id == "gas" }
        XCTAssertEqual(front(a, "2026-12-21"), ["Cumpleaños de Miguel", "Apuntar la cita"]); XCTAssertEqual(a.tasks.first?.title, "Comprar el regalo de Marta")
        XCTAssertEqual(front(a, "2026-12-25").last, "Cumpleaños de Marta")
        XCTAssertEqual(front(quiet(agenda()), "2026-12-21"), [])
    }
}
