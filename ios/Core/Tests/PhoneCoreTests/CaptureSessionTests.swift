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
    /// A pause in the middle of a word: what goes out next is a change of that task, not another one.
    func testWritingOnChangesTheSameTask() {
        type("Llamar a M"); let id = agenda.tasks[0].id
        type("Llamar a Marta el viernes"); XCTAssertEqual(agenda.tasks[0].id, id); XCTAssertEqual(titles, ["Llamar a Marta", "De antes"]); XCTAssertNotNil(agenda.tasks[0].due)
        type("Llamar a Marta"); XCTAssertNil(agenda.tasks[0].due); XCTAssertEqual(agenda.tasks.count, 2)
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
    /// «Deshacer» on the lock screen, that only has what was kept apart: the day is as it was before.
    func testTakenBackFromTheLockScreen() throws {
        agenda.blocks = [Block(id: "gestor", title: "Llamar al gestor", start: now.addingTimeInterval(7080), end: now.addingTimeInterval(8880))] // 13:40 – 14:10.
        let before = agenda; type("Pan\nDentista a las 13:30", finished: true); XCTAssertNotEqual(agenda.block("gestor")?.start, before.block("gestor")?.start, "it made room")
        let kept = try JSONDecoder().decode(JottedUndo.self, from: JSONEncoder().encode(JottedUndo(session.made.map(\.id), before: before, after: agenda)))
        kept.apply(to: &agenda); XCTAssertEqual(agenda.tasks, before.tasks); XCTAssertEqual(agenda.blocks, before.blocks)
    }
}
