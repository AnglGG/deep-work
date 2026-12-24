import XCTest
@testable import PhoneCore

/// «Buscar», on the prototype's Monday at 11:42.
final class AgendaSearchTests: XCTestCase {
    private let calendar = SpeedTests.calendar, now = SpeedTests.now
    private var sample: Agenda { .sample(now: now, calendar) }
    private func found(_ query: String, in agenda: Agenda? = nil, days: Double = 0) -> [String] {
        (agenda ?? sample).search(query, now: now.addingTimeInterval(days * 86400), calendar).map { switch $0 { case .task(let t): t.id; case .occasion(let m): m.id } }
    }
    func testWhatIsNextFirstAndTheProjectLast() {
        XCTAssertEqual(found("Estudio"), ["x1", "c", "j1", "g"], "the title by day; «Fotos y textos de la web» only says it in its project")
        XCTAssertEqual(found("danza"), ["danza", "m2", "i"], "a word in the middle of the title")
        XCTAssertEqual(found("PRACTICA"), ["danza", "practica", "a"], "no accents or capitals")
        XCTAssertEqual(found("teatro obra"), ["bd"], "all the words, in any order, also in what has passed")
        XCTAssertEqual(found("marta"), ["marta"], "the list's own dates are found too")
        XCTAssertEqual(found("factura"), ["f"]); XCTAssertEqual(found("zzz"), []); XCTAssertEqual(found("  "), [])
    }
    func testLateFirstThenNoDateThenPastThenDone() {
        var a = sample
        a.tasks = [TaskEntry(id: "hecha", title: "Pagos", done: true), TaskEntry(id: "sin", title: "Pagos"), TaskEntry(id: "tarde", title: "Pagos", due: Day(now, calendar).adding(-3, calendar))]
        a.blocks = [Block(id: "ayer", title: "Pagos", start: now.addingTimeInterval(-9000), end: now.addingTimeInterval(-7200)), Block(id: "luego", title: "Pagos", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200))]
        XCTAssertEqual(found("pagos", in: a), ["tarde", "luego", "sin", "ayer", "hecha"])
        XCTAssertEqual(found("webhook"), ["k1"], "done inside today's block")
    }
    func testAMeetingThatRepeatsIsThereOnce() {
        XCTAssertEqual(found("daily"), ["daily_20261222"], "today's is over: tomorrow's")
        XCTAssertEqual(found("daily", days: 9), ["daily_20261223"], "none left: the last one")
        XCTAssertEqual(Block(id: "abc_20261224T083000Z", title: "", start: now, end: now).series, "abc")
        XCTAssertEqual(Block(id: "mi_bloque", title: "", start: now, end: now).series, "mi_bloque")
    }
    /// What a letter costs with much more than the phone ever keeps; only measured.
    func testMeasure() {
        var a = SpeedTests.full()
        for i in 0..<2000 { let start = now.addingTimeInterval(Double(i - 700) * 3600); a.blocks.append(Block(id: "m\(i)", title: ["Comer con Ana", "Práctica de Danza", "Llamada de ventas"][i % 3] + " \(i % 50)", start: start, end: start.addingTimeInterval(3000), isEvent: true)) }
        for (name, agenda) in [("como un uso normal", SpeedTests.full()), ("2.000 bloques", a)] {
            let start = ContinuousClock.now
            for query in ["l", "ll", "lla", "llamada", "practica 4"] { _ = agenda.search(query, now: now, calendar) }
            print("BUSCAR \(name): \((ContinuousClock.now - start) / 5) por letra")
        }
    }
}
