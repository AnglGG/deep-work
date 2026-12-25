import XCTest
@testable import PhoneCore

/// What was written with two meanings: kept as it is, asked later, one touch.
final class UnclearTests: XCTestCase {
    private let calendar = SpeedTests.calendar, now = SpeedTests.now, reader = CaptureParserReader() // Monday 21 December, 11:42.
    private func labels(_ line: String, _ projects: [String] = []) -> [String] { (reader.question(line, now: now, calendar: calendar, projects: projects)?.meanings ?? []).map { $0.due.map { "\($0)" } ?? $0.project } }

    func testWhatItCouldMean() {
        XCTAssertEqual(labels("Cena el viernes 14"), ["2027-01-14", "2027-01-15"], "that 14th, or the Friday beside it"); XCTAssertEqual(labels("Dentista el lunes o el martes"), ["2026-12-22", "2026-12-28"])
        XCTAssertEqual(reader.question("Cena el viernes 14", now: now, calendar: calendar, projects: [])?.why, "El 14 de enero cae en jueves"); XCTAssertEqual(labels("Cena el viernes 14 de mayo"), [], "that one is a Friday")
        XCTAssertEqual(labels("Repasar el contrato del estudio", ["Estudio de danza", "Tienda"]), [], "the project is not asked: the answer would not reach the Mac")
        for clear in ["Cena el viernes", "Cena el viernes 25", "Pan y pilas", "Pagar 14 cajas", "Llamar a Marta mañana a las 10"] { XCTAssertEqual(labels(clear, ["Estudio de danza"]), [], clear) }
    }
    func testAskedLaterOnceADayAndTakenBackToo() {
        var a = Agenda(), session = CaptureSession("Cena el viernes 14\nPan"); session.write(to: &a, finished: true, with: reader, now: now, calendar)
        XCTAssertEqual(a.tasks.map(\.title), ["Cena el viernes 14", "Pan"], "in the list as it was written"); XCTAssertTrue(a.toClear(now: now, calendar, with: reader).isEmpty, "not at that moment")
        let later = now.addingTimeInterval(7200), asked = a.toClear(now: later, calendar, with: reader); XCTAssertEqual(asked.count, 1)
        var tomorrow = a; tomorrow.clearLater(later); XCTAssertTrue(tomorrow.toClear(now: later, calendar, with: reader).isEmpty)
        XCTAssertEqual(tomorrow.toClear(now: later.addingTimeInterval(86400), calendar, with: reader).count, 1, "tomorrow again")
        let before = a; a.clear(asked[0].unclear, as: asked[0].question.meanings[0])
        XCTAssertEqual(a.tasks[0].title, "Cena"); XCTAssertEqual(a.tasks[0].due.map { "\($0)" }, "2027-01-14"); XCTAssertTrue(a.toClear(now: later, calendar, with: reader).isEmpty)
        let after = a; AgendaUndo(before: before, after: after).apply(to: &a); XCTAssertEqual(a.tasks[0].title, "Cena el viernes 14")
        var same = before; same.clear(asked[0].unclear, as: nil); XCTAssertEqual(same.tasks, before.tasks); XCTAssertTrue(same.toClear(now: later, calendar, with: reader).isEmpty, "not asked twice")
    }
    /// A day that went by without an answer is no longer offered, and with nothing left to choose it is not asked.
    func testWhatWentByIsNotOffered() {
        var a = Agenda(), session = CaptureSession("Dentista el lunes o el martes"); session.write(to: &a, finished: true, with: reader, now: now, calendar)
        XCTAssertEqual(a.toClear(now: now.addingTimeInterval(3 * 86400), calendar, with: reader).first?.question.meanings.count, 1); XCTAssertTrue(a.toClear(now: now.addingTimeInterval(9 * 86400), calendar, with: reader).isEmpty)
    }
    /// Written on over a line, what it says now is what there is: once, and every so often as it was said.
    func testWrittenOnOneThatRepeats() {
        var a = Agenda(tasks: [TaskEntry(id: "vieja", title: "Regar", due: Day("2026-12-22"), repeats: true)]), session = CaptureSession("Sacar la basura")
        func write(_ line: String) -> String { session.text = line; session.write(to: &a, finished: true, with: reader, now: now, calendar); return a.tasks.filter { $0.id != "vieja" }.map { "\($0.title) · \($0.rule ?? "una vez") · \($0.due.map { "\($0)" } ?? "sin fecha")" }.joined(separator: ", ") }
        XCTAssertEqual(write("Sacar la basura"), "Sacar la basura · una vez · sin fecha")
        XCTAssertEqual(write("Sacar la basura cada lunes"), "Sacar la basura · FREQ=WEEKLY;BYDAY=MO · 2026-12-21"); XCTAssertEqual(a.jotted(session.made[0].id, now: now, calendar)?.said, "Cada lunes")
        XCTAssertEqual(write("Sacar la basura cada martes"), "Sacar la basura · FREQ=WEEKLY;BYDAY=TU · 2026-12-22")
        XCTAssertEqual(write("Sacar la basura el martes"), "Sacar la basura · una vez · 2026-12-22"); XCTAssertEqual(a.task("vieja")?.repeats, true, "one there was is not touched")
        // Made to repeat in Todoist while it was being corrected: the word changes, and nothing else.
        let id = session.made[0].id, i = a.tasks.firstIndex { $0.id == id }!; a.tasks[i].repeats = true; a.tasks[i].due = Day("2026-12-29")
        XCTAssertEqual(write("Sacar las basuras el martes"), "Sacar las basuras · una vez · 2026-12-29"); XCTAssertEqual(session.made[0].id, id); XCTAssertEqual(a.task(id)?.repeats, true)
        // And written here as one that comes back, a letter more is the same one.
        _ = write("Sacar la basura cada lunes"); let one = session.made[0].id; XCTAssertEqual(write("Sacar las basuras cada lunes"), "Sacar las basuras · FREQ=WEEKLY;BYDAY=MO · 2026-12-21"); XCTAssertEqual(session.made[0].id, one); XCTAssertEqual(session.made[0].place, "En la lista, cada lunes")
        XCTAssertNil(reader.question("Repasar el contrato del estudio cada lunes", now: now, calendar: calendar, projects: ["Estudio de danza"]), "asked later, it would put back the day it began")
    }
}
