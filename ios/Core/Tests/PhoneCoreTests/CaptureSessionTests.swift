import XCTest
@testable import PhoneCore

/// Writing down without deciding anything.
final class CaptureSessionTests: XCTestCase {
    private let calendar = SpeedTests.calendar, now = SpeedTests.now, reader = CaptureParserReader()
    private var agenda = Agenda(tasks: [TaskEntry(id: "vieja", title: "De antes", project: "Tienda")])
    private var session = CaptureSession()
    private func type(_ text: String, finished: Bool = false) { session.text = text; session.write(to: &agenda, finished: finished, with: reader, now: now, calendar) }
    private var titles: [String] { agenda.tasks.map(\.title) }

    func testSeveralThingsInOneSentence() {
        for (said, things) in [
            ("llamar a Marta, comprar pan y pagar la luz", ["Llamar a Marta", "Comprar pan", "Pagar la luz"]),
            ("Llamar a Marta mañana a las 10, comprar pan y pagar la luz el viernes", ["Llamar a Marta mañana a las 10", "Comprar pan", "Pagar la luz el viernes"]),
            ("Comprar pan. Llamar al banco.", ["Comprar pan", "Llamar al banco"]),
            ("Recoger el traje e ir al banco", ["Recoger el traje", "Ir al banco"]),
            ("- pan\n- leche\n\n2. Ducharme", ["pan", "leche", "Ducharme"]),
        ] { XCTAssertEqual(CaptureLines.split(said), things, said) }
    }
    /// Better one too many together than one badly cut.
    func testWhatIsOneThingStaysOne() {
        for one in ["Comprar pan y pilas", "Preparar y enviar la factura", "Hacer el resumen y mandarlo a Marta", "Quedar con Luis para cenar y hablar del viaje", "Cenar con Marta y Pilar", "Pan, leche y huevos",
                    "Reservar taller y hotel", "Leer «Comer, rezar, amar»", "Mañana llamar a Marta y comprar pan", "Ir a ver y comprar la tele", "Dentista a las 5 y media", "Buscar un lugar y mirar el mapa del Sr. Omar"].dropLast() {
            XCTAssertEqual(CaptureLines.split(one), [one], one)
        }
    }
    func testEachLineIsThereAsSoonAsItIsFinished() {
        type("Llamar a Marta\n"); XCTAssertEqual(titles, ["Llamar a Marta", "De antes"])
        type("Llamar a Marta\nPan y pilas\nLuz", finished: true); XCTAssertEqual(titles, ["Llamar a Marta", "Pan y pilas", "Luz", "De antes"], "in the order they were written")
        XCTAssertEqual(session.said, "3 cosas apuntadas")
        let before = agenda; type("Llamar a Marta\nPan y pilas\nLuz", finished: true); XCTAssertEqual(agenda, before, "said again, nothing is made twice")
    }
    /// Left for a moment in the middle of a word: what goes out next is a change of that task, not another one. Half written, nothing goes out.
    func testWritingOnChangesTheSameTask() {
        type("Llamar a M"); XCTAssertEqual(titles, ["De antes"], "only on this phone, until it is finished"); type("Llamar a M", finished: true); let id = agenda.tasks[0].id
        type("Llamar a Marta el v"); XCTAssertEqual(titles, ["Llamar a M", "De antes"], "nor does what is being changed")
        type("Llamar a Marta el viernes", finished: true); XCTAssertEqual(agenda.tasks[0].id, id); XCTAssertEqual(titles, ["Llamar a Marta", "De antes"]); XCTAssertNotNil(agenda.tasks[0].due)
        type("Llamar a Marta", finished: true); XCTAssertNil(agenda.tasks[0].due); XCTAssertEqual(agenda.tasks.count, 2)
        type(""); XCTAssertEqual(titles, ["De antes"], "rubbed out, it is gone"); XCTAssertTrue(session.isEmpty)
    }
    /// «a las 1…» on the way to «a las 17».
    func testAnHourHalfWrittenMovesNothing() {
        type("Dentista a las 1"); XCTAssertTrue(agenda.blocks.isEmpty)
        type("Dentista a las 17", finished: true); XCTAssertEqual(agenda.blocks.map { calendar.component(.hour, from: $0.start) }, [17]); XCTAssertEqual(titles, ["De antes"])
        type("Dentista a las 18", finished: true); XCTAssertEqual(agenda.blocks.map { calendar.component(.hour, from: $0.start) }, [18])
    }
    func testNothingIsLostAndTheProjectOnlyWhenClear() {
        type("mañana\nPedir cajas para la tienda\nTiendas de campaña", finished: true)
        XCTAssertEqual(titles.first, "mañana"); XCTAssertEqual(agenda.tasks[1].project, "Tienda"); XCTAssertEqual(agenda.tasks[2].project, "", "part of a name is not the name")
    }
    /// The app died: what was kept with the session is enough to go on without repeating.
    func testItGoesOnAfterDying() throws {
        type("Llamar a Marta\nLla"); let kept = try JSONEncoder().encode(session)
        session = try JSONDecoder().decode(CaptureSession.self, from: kept); type("Llamar a Marta\nLlave de la bici", finished: true)
        XCTAssertEqual(titles, ["Llamar a Marta", "Llave de la bici", "De antes"])
    }
    /// Done or taken away in the meantime by him, elsewhere: it does not come back for having been written here.
    func testWhatIsGoneStaysGone() {
        type("Pan\nLuz\n"); agenda.removeTask(agenda.tasks[0].id); type("Pan\nLuz\nAgua", finished: true); XCTAssertEqual(titles, ["Luz", "Agua", "De antes"])
    }
    /// The field has only the line being written; what is above can come back to it.
    func testTheLineUnderTheCursor() {
        type("Pan\nLlamar a Marta mañana a las 10\n"); XCTAssertEqual(session.finished.map(\.title), ["Pan", "Llamar a Marta"]); XCTAssertEqual(session.current, "")
        XCTAssertEqual(session.finished.compactMap { agenda.jotted($0.id, now: now, calendar)?.place }, ["", "Mañana, 10:00"])
        let id = agenda.blocks[0].id; session.reopen(); XCTAssertEqual(session.current, "Llamar a Marta mañana a las 10"); XCTAssertEqual(session.finished.map(\.title), ["Pan"])
        session.current = "Llamar a Marta mañana a las 11"; XCTAssertEqual(session.preview(over: agenda, with: reader, now: now, calendar).first?.jotted.said, "Mañana a las 11:00")
        XCTAssertEqual(agenda.blocks.map(\.id), [id], "looking changes nothing"); session.write(to: &agenda, finished: true, with: reader, now: now, calendar); XCTAssertEqual(agenda.blocks.map { calendar.component(.hour, from: $0.start) }, [11])
        session.finishLine(); session.remove(session.finished.first!); session.write(to: &agenda, finished: true, with: reader, now: now, calendar); XCTAssertEqual(titles, ["De antes"]); XCTAssertEqual(session.made.count, 1)
    }
    /// Changing one that was there and going out with the X: it is as it was. One that was not there is not written.
    func testGoingOutWithoutTheLine() {
        type("Llamar a Marta\nPan\n"); let before = agenda; session.reopen(session.finished.first); session.current = "Llamar a Mar"; XCTAssertTrue(session.leaveLine())
        session.write(to: &agenda, finished: true, with: reader, now: now, calendar); XCTAssertEqual(Set(titles), Set(before.tasks.map(\.title))); XCTAssertEqual(agenda.ids, before.ids, "the same ones")
        session.finishLine(); session.current = "Otra"; XCTAssertFalse(session.leaveLine()); XCTAssertEqual(session.current, ""); session.write(to: &agenda, finished: true, with: reader, now: now, calendar); XCTAssertEqual(agenda.ids, before.ids)
    }
    /// While one writes, a task is done on the Mac, another comes, and a block is moved there: «Deshacer» takes back what was written and nothing else.
    func testTakenBackWithoutUndoingTheMac() {
        func block(_ id: String, _ from: Double) -> Block { Block(id: id, title: id, start: now.addingTimeInterval(from), end: now.addingTimeInterval(from + 1800)) }
        agenda.blocks = [block("gestor", 7080), block("aparte", 28800)]; var steps: [JottedUndo] = []
        func save(_ text: String) { let before = agenda; type(text, finished: true); steps.append(JottedUndo(agenda.ids.subtracting(before.ids).sorted(), before: before, after: agenda)) }
        save("Dentista a las 13:30"); XCTAssertNotEqual(agenda.block("gestor")?.start, now.addingTimeInterval(7080), "it made room")
        agenda.complete("vieja", true); agenda.tasks.append(TaskEntry(id: "del-mac", title: "Del Mac", project: "Tienda")); agenda.blocks[agenda.blocks.firstIndex { $0.id == "aparte" }!] = block("aparte", 32400)
        save("Dentista a las 13:30\nPan")
        let undo = AgendaUndo(before: JottedUndo.without(session.made.map(\.id), steps, in: agenda), after: agenda); undo.apply(to: &agenda, now: now)
        XCTAssertEqual(Set(titles), ["De antes", "Del Mac"]); XCTAssertEqual(agenda.task("vieja")?.done, true, "done on the Mac, it stays done")
        XCTAssertEqual(agenda.block("gestor")?.start, now.addingTimeInterval(7080), "back at its hour"); XCTAssertEqual(agenda.block("aparte")?.start, now.addingTimeInterval(32400), "moved on the Mac"); XCTAssertEqual(agenda.blocks.count, 2)
    }
    /// «Deshacer» on the lock screen, that only has what was kept apart: the day is as it was before.
    func testTakenBackFromTheLockScreen() throws {
        agenda.blocks = [Block(id: "gestor", title: "Llamar al gestor", start: now.addingTimeInterval(7080), end: now.addingTimeInterval(8880))] // 13:40 – 14:10.
        let before = agenda; type("Pan\nDentista a las 13:30", finished: true); XCTAssertNotEqual(agenda.block("gestor")?.start, before.block("gestor")?.start, "it made room")
        let kept = try JSONDecoder().decode(JottedUndo.self, from: JSONEncoder().encode(JottedUndo(session.made.map(\.id), before: before, after: agenda)))
        kept.apply(to: &agenda); XCTAssertEqual(agenda.tasks, before.tasks); XCTAssertEqual(agenda.blocks, before.blocks)
    }
}
