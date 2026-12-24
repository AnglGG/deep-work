import XCTest
@testable import PhoneCore

final class ListeningTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)
    /// Each step a tenth of a second: what had been said and how loud it was. When it ended.
    private func ends(_ steps: [(String, Double, Int)]) -> (Listening.State, Double)? {
        var ear = Listening(now: start), t = 0.0
        for (said, level, tenths) in steps { for _ in 0..<tenths { t += 0.1; let state = ear.hear(said, level: level, now: start.addingTimeInterval(t)); if state != .going { return (state, (t * 10).rounded() / 10) } } }
        return nil
    }
    func testItEndsAfterTwoSecondsQuiet() {
        XCTAssertNil(ends([("", 0.01, 20), ("Llamar", 0.3, 5), ("Llamar a Marta", 0.3, 5), ("Llamar a Marta", 0.01, 19)]))
        let done = ends([("", 0.01, 10), ("Llamar a Marta", 0.3, 5), ("Llamar a Marta", 0.01, 60)]); XCTAssertEqual(done?.0, .over); XCTAssertEqual(done!.1, 3.1, accuracy: 0.6)
        XCTAssertEqual(ends([("", 0.01, 100)])?.0, .nothing)
    }
    /// With noise all around, silence is that no more words come.
    func testNoiseDoesNotKeepItOpen() {
        let done = ends([("Pan", 0.4, 5), ("Pan", 0.4, 100)]); XCTAssertEqual(done?.0, .over); XCTAssertLessThan(done!.1, 5)
    }
    func testSaidAsItWouldBeWritten() {
        XCTAssertEqual(Spoken.written("Llamar a Marta mañana a las diez, comprar pan y pagar la luz."), "Llamar a Marta mañana a las 10, comprar pan y pagar la luz")
        XCTAssertEqual(Spoken.written("Comprar pan y pilas. Mandarle a Luis la factura el viernes."), "Comprar pan y pilas\nMandarle a Luis la factura el viernes")
        XCTAssertEqual(Spoken.written("Comer a la una. Quedar con las dos hermanas"), "Comer a la 1\nQuedar con las dos hermanas")
        var a = Agenda(), session = CaptureSession(Spoken.written("Llamar a Marta mañana a las diez. Comprar pan y pagar la luz")); session.write(to: &a, finished: true, with: CaptureParserReader(), now: SpeedTests.now, SpeedTests.calendar)
        XCTAssertEqual(a.blocks.map { SpeedTests.calendar.component(.hour, from: $0.start) }, [10]); XCTAssertEqual(a.tasks.map(\.title), ["Comprar pan", "Pagar la luz"])
    }
}
