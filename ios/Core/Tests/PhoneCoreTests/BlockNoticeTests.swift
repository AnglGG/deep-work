import SyncDomain
import XCTest
@testable import PhoneCore

/// The notice of a block: when it comes, what takes it away, and what its buttons do late.
final class BlockNoticeTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    private let today = Day(year: 2026, month: 12, day: 21)
    private func at(_ h: Double) -> Date { today.start(calendar).addingTimeInterval((h * 3600).rounded()) }
    override func setUp() { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")! }
    private var day: Agenda {
        Agenda(blocks: [Block(id: "a", title: "Conectar pagos", start: at(10), end: at(11.5)), Block(id: "c", title: "Comer con Ana", start: at(14), end: at(15), isEvent: true),
                        Block(id: "r", title: "Daily", start: at(16), end: at(16.5), isEvent: true, join: URL(string: "https://meet.example.com/x")), Block(id: "b", title: "Danza", start: at(17), end: at(18))])
    }
    private func plan(_ a: Agenda, _ h: Double, _ pending: Set<String> = []) -> [PlannedNotice] { NoticePlan.make(a.plain, now: at(h), calendar, pending: pending) }
    private func said(_ a: Agenda, _ h: Double) -> [String: Date] { Dictionary(uniqueKeysWithValues: plan(a, h).map { ($0.block!.id, $0.at) }) }

    func testHisBlocksOnTheHourMeetingsAMinuteBeforeAndTheRestSilent() {
        XCTAssertEqual(said(day, 9), ["a": at(10), "r": at(16 - 1 / 60.0), "b": at(17)])
        XCTAssertEqual(plan(day, 9).first?.body, "10:00 – 11:30"); XCTAssertTrue(plan(day, 9)[0].later)
        XCTAssertNil(said(day, 10)["a"], "its hour gone by, once is enough")
    }
    func testWhatIsBegunMovedOrGoneSaysNothing() {
        var a = day; let notice = plan(a, 9)[0].block!
        a.start("a", now: at(9.5), calendar); XCTAssertNil(said(a, 9.6)["a"]); XCTAssertFalse(a.stands(notice, now: at(9.6)))
        // The one that runs past another's hour holds it until its end; not a meeting. Paused, it does not.
        var long = day; long.blocks[0].end = at(17.5); long.blocks[0].work = Work(start: at(10))
        XCTAssertEqual(said(long, 10.5), ["r": at(16 - 1 / 60.0), "b": at(17.5)])
        long.pause(now: at(11), calendar); XCTAssertEqual(Set(said(long, 11).keys), ["r", "b"])
        a = day; a.move("a", to: at(12), now: at(9), calendar); XCTAssertEqual(said(a, 9)["a"], at(12)); XCTAssertFalse(a.stands(notice, now: at(10.1)))
        a = day; a.removeBlock("a"); XCTAssertNil(said(a, 9)["a"]); XCTAssertFalse(a.stands(notice, now: at(10.1)))
        XCTAssertTrue(day.stands(notice, now: at(10.1))); XCTAssertFalse(day.stands(notice, now: at(11.5)))
    }
    func testAMacThatKeepsItHoldsThisOneTwoMinutes() {
        var a = day; let key = plan(a, 9)[0].id, later = at(10).addingTimeInterval(NoticePlan.patience)
        a.mac = [MacNotice(block: "a", start: at(10), given: false)]
        XCTAssertEqual(said(a, 9.9)["a"], later); XCTAssertEqual(plan(a, 10.01, [key]).first?.at, later)
        XCTAssertNil(said(a, 10.01)["a"], "already given here: what the Mac says late does not repeat it")
        // It lets go of it after the hour: now.
        a.mac = nil; XCTAssertEqual(plan(a, 10.01, [key]).first?.at, at(10.01).addingTimeInterval(1))
        a.mac = [MacNotice(block: "a", start: at(10), given: true)]; XCTAssertNil(plan(a, 10.01, [key]).first { $0.id == key })
        // It spoke of another hour.
        a.mac = [MacNotice(block: "a", start: at(9), given: true)]; XCTAssertEqual(said(a, 9.5)["a"], at(10))
    }
    func testTheButtonsPressedLateLeaveTheDayRight() {
        let notice = plan(day, 9)[0].block!
        func press(_ h: Double, _ a: Agenda, _ body: (inout Agenda) -> Void) -> Agenda { var a = a; body(&a); return a }
        // Begun already, here or on the Mac; or another one is running: nothing.
        var begun = day; begun.start("a", now: at(10), calendar)
        XCTAssertEqual(press(10.3, begun) { $0.start(notice, now: at(10.3), calendar); $0.postpone(notice, now: at(10.3), calendar) }, begun)
        var done = begun; done.finish(now: at(10.5), calendar)
        XCTAssertEqual(press(10.6, done) { $0.start(notice, now: at(10.6), calendar) }, done)
        var other = day; other.start("b", now: at(10.1), calendar)
        XCTAssertEqual(press(10.3, other) { $0.start(notice, now: at(10.3), calendar) }, other)
        // Its hour gone by: it begins now, once, with its length.
        let late = press(12, day) { $0.start(notice, now: at(12), calendar) }
        XCTAssertEqual(late.running(at: at(12))?.id, "a"); XCTAssertEqual(late.block("a")?.start, at(12)); XCTAssertEqual(late.blocks.count, day.blocks.count)
        // Yesterday's.
        XCTAssertEqual(press(34, day) { $0.start(notice, now: at(34), calendar); $0.postpone(notice, now: at(34), calendar) }, day)
        // «En 15 min» pushes the next ones, as a drag does.
        var tight = day; tight.blocks.append(Block(id: "d", title: "Correos", start: at(11.5), end: at(12)))
        let moved = press(10, tight) { $0.postpone(notice, now: at(10), calendar) }
        XCTAssertEqual(moved.block("a")?.start, at(10.25)); XCTAssertEqual(moved.block("d")?.start, at(11.75)); XCTAssertEqual(said(moved, 10)["a"], at(10.25))
        // Nowhere to put it: the button is not offered.
        XCTAssertEqual(plan(Agenda(blocks: [Block(id: "n", title: "Noche", start: at(22), end: at(24))]), 21).first?.later, false)
    }
    /// The Mac asleep and the app closed since Friday.
    func testEveryDayOfThePhotoIsScheduled() {
        let start = today.adding(12, calendar).at(minutes: 540, calendar)
        XCTAssertEqual(plan(Agenda(blocks: [Block(id: "x", title: "Lunes", start: start, end: start.addingTimeInterval(3600))]), 9).map(\.at), [start])
    }
    /// «En 15 min» would leave the last block under this one, with no room left in the day: it is not offered, and pressed in an old notice it changes nothing.
    func testPuttingItOffNeverLeavesAnotherUnderIt() {
        let full = Agenda(blocks: [Block(id: "n", title: "Repaso", start: at(22), end: at(23)), Block(id: "u", title: "Leer", start: at(23), end: at(24))])
        let notice = plan(full, 21)[0]; XCTAssertFalse(notice.later)
        var a = full; XCTAssertFalse(a.postpone(notice.block!, now: at(22), calendar)); XCTAssertEqual(a, full)
        a.removeBlock("u"); XCTAssertTrue(plan(a, 21)[0].later)
    }
    /// The button says fifteen minutes: with a meeting there it would end up after it. Two that already shared their hours are no reason not to.
    func testFifteenMinutesOrNothing() {
        let a = Block(id: "a", title: "Danza", start: at(10), end: at(11)), wall = Agenda(blocks: [a, Block(id: "m", title: "Daily", start: at(11), end: at(11.25), isEvent: true)]), notice = plan(wall, 9)[0]
        var pressed = wall; XCTAssertFalse(notice.later); XCTAssertFalse(pressed.postpone(notice.block!, now: at(10), calendar)); XCTAssertEqual(pressed, wall)
        var both = Agenda(blocks: [a, Block(id: "x", title: "Leer", start: at(22), end: at(23.75)), Block(id: "y", title: "Repaso", start: at(23), end: at(24))])
        XCTAssertTrue(plan(both, 9)[0].later); XCTAssertTrue(both.postpone(notice.block!, now: at(10), calendar)); XCTAssertEqual(both.block("a")?.start, at(10.25)); XCTAssertEqual(both.block("y")?.start, at(23))
    }
    /// Heard of less than a minute before: now, and once.
    func testAMeetingHeardOfAtTheLastMoment() {
        let late = 16 - 0.5 / 60, notice = plan(day, late).first
        XCTAssertEqual(notice?.block?.id, "r"); XCTAssertEqual(notice?.at, at(late).addingTimeInterval(1))
        XCTAssertNotEqual(NoticePlan.make(day.plain, now: at(late), calendar, known: [notice!.id]).first?.block?.id, "r"); XCTAssertNil(said(day, 16)["r"])
    }
    /// The Mac measures something that is no block: what comes meanwhile waits for its end, and is never lost.
    @MainActor func testASessionOfTheMacWithoutABlockHoldsThem() throws {
        var picture = SyncPicture(days: SyncSpan(start: at(0), end: at(24)), blocks: [SyncBlock(id: "a", title: "Pagos", span: SyncSpan(start: at(10), end: at(11))), SyncBlock(id: "b", title: "Danza", span: SyncSpan(start: at(17), end: at(18)))])
        func read(_ h: Double) -> Agenda { Connection.agenda(picture, over: Agenda(), now: at(h), calendar) }
        let notice = plan(read(9), 9)[0].block!
        picture.work = SyncWork(block: "session:1", title: "Suelto", since: at(9.5), done: 600, target: 4200)
        XCTAssertEqual(said(read(9.6), 9.6), ["a": at(10.5), "b": at(17)], "half past ten, if nothing more is heard"); XCTAssertFalse(read(10.1).stands(notice, now: at(10.1)))
        XCTAssertEqual(plan(read(10.1), 10.1, [notice.key]).first?.at, at(10.5)); XCTAssertTrue(plan(read(9.6), 9.6)[0].later)
        // The photo that says it ended: at once, or at its hour.
        var over = picture; over.work = nil; let after = Connection.agenda(over, over: Agenda(), now: at(10.1), calendar)
        XCTAssertEqual(plan(after, 10.1, [notice.key]).first?.at, at(10.1).addingTimeInterval(1)); XCTAssertEqual(said(after, 9.7)["a"], at(10))
        var a = read(10.1); let before = a; a.start(notice, now: at(10.1), calendar); XCTAssertEqual(a, before)
        picture.work?.target = nil; XCTAssertEqual(Set(said(read(9.6), 9.6).keys), ["b"], "one without an end does not silence the whole day")
        picture.work?.since = nil; XCTAssertEqual(Set(said(read(9.6), 9.6).keys), ["a", "b"]); picture.work = nil; XCTAssertNil(read(9.6).macWorksUntil)
        XCTAssertNil(try JSONDecoder().decode(Agenda.self, from: Data(OldFileTests.old.utf8)).macWorksUntil)
    }
    /// What the buttons of the lock screen do with what comes next.
    func testPausingAndEndingBringTheNextOneBack() {
        var a = day; a.blocks = [Block(id: "a", title: "Pagos", start: at(10), end: at(17.5), work: Work(start: at(10))), day.blocks[3]]; XCTAssertEqual(said(a, 11)["b"], at(17.5))
        var paused = a; paused.pause(now: at(11), calendar); XCTAssertEqual(said(paused, 11)["b"], at(17))
        a.finish(now: at(11), calendar); XCTAssertEqual(said(a, 11)["b"], at(17))
        paused.resume(now: at(12), calendar); XCTAssertEqual(said(paused, 12)["b"], at(18.5), "pushed by the pause, it says its new hour")
    }
    /// In real defaults, that take only lists: the app closed the first time it was allowed to give a notice.
    func testWhatWasScheduledIsRememberedForADay() {
        let name = UUID().uuidString, defaults = UserDefaults(suiteName: name)!, memory = NoticeMemory(defaults); defer { defaults.removePersistentDomain(forName: name) }
        let keys = plan(day, 9).map(\.id); memory.remember(keys, now: at(9)); XCTAssertEqual(NoticeMemory(UserDefaults(suiteName: name)).known, Set(keys)); XCTAssertEqual(keys.count, 3)
        memory.remember(["bloque-z@\(Int(at(40).timeIntervalSince1970))"], now: at(36)); XCTAssertEqual(memory.known.count, 3, "ten o'clock's is over a day old")
        XCTAssertEqual(memory.owed, []); memory.owe(Set(keys)); XCTAssertEqual(NoticeMemory(UserDefaults(suiteName: name)).owed, Set(keys)); memory.owe([]); XCTAssertEqual(memory.owed, [])
    }
    /// iOS keeps 64: the closest, and never fewer than four dates.
    func testAFullFortnight() {
        func blocks(_ n: Int) -> [Block] { (0..<n).map { Block(id: "x\($0)", title: "\($0)", start: at(10 + Double($0) * 5), end: at(11 + Double($0) * 5)) } }
        func bills(_ day: Int) -> [TaskEntry] { (0..<5).map { TaskEntry(id: "t\($0)", title: "\($0)", due: today.adding(day + $0, calendar)) } }
        let near = plan(Agenda(tasks: bills(1), blocks: blocks(60)), 9); XCTAssertEqual(near.count, 64)
        XCTAssertEqual(near.filter { $0.block == nil }.count, 5, "one for each day, before a block of twelve days ahead"); XCTAssertFalse(near.contains { $0.block?.id == "x59" })
        let far = plan(Agenda(tasks: bills(20), blocks: blocks(80)), 9)
        XCTAssertEqual(far.filter { $0.block == nil }.count, 4); XCTAssertEqual(far.filter { $0.block != nil }.map(\.block!.id), (0..<60).map { "x\($0)" })
    }
    /// Since when it is on the Mac's screen: only when it is late, and the versions before it go on without it, both ways.
    func testTheHourItWasShownIsOptional() throws {
        struct Older: Codable, Equatable { var block: String, start: Date, given: Bool }
        var alert = SyncAlert(block: "a", start: at(10)); XCTAssertFalse(String(decoding: try SyncCoding.encode(alert), as: UTF8.self).contains("since"))
        alert.since = at(10.5); let sent = try SyncCoding.encode(alert), older = Older(block: "a", start: at(10), given: false)
        XCTAssertEqual(try SyncCoding.decode(Older.self, sent), older, "what the iPhone he has now reads"); XCTAssertEqual(try SyncCoding.decode(SyncAlert.self, sent), alert)
        XCTAssertNil(try SyncCoding.decode(SyncAlert.self, SyncCoding.encode(older)).since, "what a Mac without it sends")
        // Without it, the iPhone counts from its hour; with it, from then.
        var a = Agenda(blocks: [Block(id: "a", title: "Danza", start: at(10), end: at(12))]); let key = Set([BlockNotice(a.blocks[0]).key])
        a.mac = [MacNotice(block: "a", start: at(10), given: false)]; XCTAssertEqual(plan(a, 10.5, key).first?.at, at(10.5).addingTimeInterval(1))
        a.mac![0].since = at(10.5); XCTAssertEqual(plan(a, 10.5, key).first?.at, at(10.5).addingTimeInterval(NoticePlan.patience))
    }
    /// The Mac's app and the iPhone's are not updated at once.
    func testPhotosWithAndWithoutTheFieldAreRead() throws {
        var photo = SyncPhoto(log: 1, number: 1, takenAt: at(9), picture: SyncPicture(days: SyncSpan(start: at(0), end: at(24)), blocks: [SyncBlock(id: "a", title: "A", span: SyncSpan(start: at(10), end: at(11)))]))
        let old = try SyncCoding.encode(photo); XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("alerts"), "what an older Mac sends")
        XCTAssertNil(try SyncCoding.decode(SyncPhoto.self, old).picture.alerts)
        photo.picture.alerts = [SyncAlert(block: "a", start: at(10))]
        let new = try SyncCoding.encode(photo), text = String(decoding: new, as: UTF8.self)
        XCTAssertEqual(try SyncCoding.decode(SyncPhoto.self, new), photo); XCTAssertEqual(photo.needs, 1, "an older iPhone goes on reading it")
        // As the older iPhone reads it: a key it does not know.
        XCTAssertEqual(try SyncCoding.decode(SyncPhoto.self, Data(text.replacingOccurrences(of: "\"alerts\"", with: "\"unknown\"").utf8)).picture.blocks, photo.picture.blocks)
    }
}
