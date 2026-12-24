import DayDomain
import SyncDomain
import XCTest
@testable import PhoneCore

/// How a day went: what was measured, against what it was meant to be.
final class DayTallyTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    private let today = Day(year: 2026, month: 12, day: 21)
    override func setUp() { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")! }
    private func at(_ h: Double, _ plus: Int = 0) -> Date { today.adding(plus, calendar).start(calendar).addingTimeInterval((h * 3600).rounded()) }
    private func block(_ id: String, _ from: Double, _ to: Double, _ project: String = "") -> Block { Block(id: id, title: id, project: project, start: at(from), end: at(to)) }
    private func said(_ a: Agenda, _ h: Double, _ plus: Int = 0) -> String? {
        a.tally(of: today, now: at(h, plus), calendar).map { t in "\(t.all.said) · \(Int(t.all.unmeasured / 60)) · " + t.parts.map { "\($0.project): \($0.said)" }.joined(separator: ", ") }
    }

    func testTheDayInOneLine() {
        var a = Agenda(blocks: [block("a", 9, 11, "Tienda"), block("b", 12, 13, "Estudio"), block("c", 16, 17.5, "Tienda"), Block(id: "cita", title: "Comer", start: at(14), end: at(15), isEvent: true)])
        XCTAssertNil(said(a, 8), "all to come"); a.start("a", now: at(9.25), calendar); XCTAssertNil(said(a, 10)); a.finish(now: at(10.25), calendar)
        XCTAssertNil(said(a, 15), "there is one left"); XCTAssertNil(a.tally(of: today.adding(1, calendar), now: at(15), calendar))
        // One hour of the two it was meant to be; the others went by, and nobody says that nothing was done in them.
        XCTAssertEqual(said(a, 18), "1 h de 4 h 30 · 150 · Tienda: 1 h de 3 h 30, Estudio: 1 h sin medir")
        a.didIt("b"); XCTAssertEqual(said(a, 10, 1), "2 h de 4 h 30 · 90 · Tienda: 1 h de 3 h 30, Estudio: 1 h de 1 h", "and it stays, seen from another day")
    }
    /// Still being measured, there is no sum yet: on the Mac past its hour, or here past midnight. And begun and ended at once there is nothing to say.
    func testStillGoingOnThereIsNoSum() {
        var a = Agenda(blocks: [block("a", 16, 17)]); a.blocks[0].work = Work(start: at(16)); a.blocks[0].work!.onMac = true; XCTAssertNil(said(a, 17.25)); XCTAssertNil(said(a, 1, 1))
        a.blocks[0].work!.end = at(17.5); a.blocks[0].work!.counted = 5400; XCTAssertEqual(said(a, 18), "1 h 30 · 0 · : 1 h 30")
        a = Agenda(blocks: [Block(id: "n", title: "n", start: at(23), end: at(25))]); a.blocks[0].work = Work(start: at(23)); XCTAssertNil(said(a, 0.2, 1)); XCTAssertNotNil(said(a, 2, 1))
        a = Agenda(blocks: [block("a", 9, 10)]); a.start("a", now: at(9), calendar); a.finish(now: at(9).addingTimeInterval(5), calendar); XCTAssertNil(said(a, 12))
    }
    /// Longer than it was meant to be, with a pause, and one more quarter of an hour asked for: the plan is the one there was.
    func testThePlanIsTheOneThereWas() {
        var a = Agenda(blocks: [block("a", 9, 10)]); a.start("a", now: at(9), calendar); a.pause(now: at(9.5), calendar); a.resume(now: at(9.75), calendar); a.resize("a", to: at(11), now: at(10), calendar)
        a.finish(now: at(10.75), calendar); XCTAssertEqual(said(a, 12), "1 h 30 de 1 h · 0 · : 1 h 30 de 1 h")
        // Moved to be longer before it began, that was the plan.
        a = Agenda(blocks: [block("a", 9, 10)]); a.resize("a", to: at(11), now: at(8), calendar); a.start("a", now: at(9), calendar); a.finish(now: at(10), calendar); XCTAssertEqual(said(a, 12), "1 h de 2 h · 0 · : 1 h de 2 h")
    }
    /// Measured on the Mac: against what was seen here before it began; and if it was not seen, no plan is made up.
    @MainActor func testMeasuredOnTheMac() {
        func picture(_ worked: Int?) -> SyncPicture { SyncPicture(days: SyncSpan(start: at(0), end: at(0, 14)), blocks: [SyncBlock(id: "a", title: "a", span: SyncSpan(start: at(9), end: at(11)), worked: worked ?? 0, workedUntil: worked.map { _ in at(10) }, finished: worked != nil)]) }
        let seen = Connection.agenda(picture(nil), over: Agenda(), now: at(8), calendar), ended = Connection.agenda(picture(3000), over: seen, now: at(12), calendar)
        XCTAssertEqual(said(ended, 12), "50 min de 2 h · 0 · : 50 min de 2 h"); let again = Connection.agenda(picture(3000), over: ended, now: at(12), calendar); XCTAssertEqual(again, ended, "the next photo changes nothing")
        XCTAssertEqual(said(Connection.agenda(picture(3000), over: Agenda(), now: at(12), calendar), 12), "50 min · 0 · : 50 min")
        // Known of one and not of the other: the sum says no plan either.
        var a = ended; var other = block("b", 12, 13); other.work = Work(start: at(12), end: at(13)); a.blocks.append(other); XCTAssertEqual(said(a, 14), "1 h 50 · 0 · : 1 h 50")
    }
}
