import XCTest
@testable import PhoneCore

/// The buttons of a block's notice, with the Mac slow or gone.
@MainActor final class NoticeReplyTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian), order: [String] = []
    private let today = Day(year: 2026, month: 12, day: 21), silent = Task<Void, Never> { try? await Task.sleep(for: .seconds(3600)) }
    override func setUp() async throws { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")! }
    override func tearDown() async throws { silent.cancel() }
    private func at(_ h: Double) -> Date { today.start(calendar).addingTimeInterval((h * 3600).rounded()) }
    private func block(_ id: String, _ from: Double, _ to: Double) -> Block { Block(id: id, title: id, start: at(from), end: at(to)) }
    private func reply(_ store: MemoryAgendaStore, _ mac: @escaping () -> Task<Void, Never>) -> NoticeReply {
        NoticeReply(store, now: { self.at(10) }, calendar) { self.order.append("al Mac con \(store.read().block("a")!.start == self.at(10) ? "las 10" : "otra hora")"); return mac() }
    }

    /// He presses and puts the phone away. Asking the Mac first, for up to two seconds, iOS could stop the app with nothing kept.
    func testLaterIsKeptBeforeTheMacIsAsked() async throws {
        let store = MemoryAgendaStore(Agenda(blocks: [block("a", 10, 11), block("b", 11, 12)])), notice = BlockNotice(store.read().blocks[0])
        let full = try await reply(store, { self.silent }).later(notice) { self.order.append("avisos"); XCTAssertEqual(store.read().block("a")!.start, self.at(10.25)) }
        XCTAssertNil(full); XCTAssertEqual(order, ["al Mac con otra hora", "avisos"], "kept, sent without waiting, and its new notice before iOS is told that it is done")
    }
    func testDoneAndTomorrowToo() async throws {
        for answer in [DueAnswer.done, .tomorrow] {
            let store = MemoryAgendaStore(Agenda(tasks: [TaskEntry(id: "luz", title: "Luz", due: today)])); var kept: [Bool] = []
            func has() -> Bool { let task = store.read().task("luz")!; return answer == .done ? task.done : task.due == today.adding(1, calendar) }
            try await NoticeReply(store, now: { self.at(10) }, calendar, sync: { kept.append(has()); return self.silent }).settle(DueThing(id: "luz", task: true, moves: true), answer) { kept.append(has()) }
            XCTAssertEqual(kept, [true, true], "kept before the Mac hears of it, that never answers")
        }
    }
    func testLaterWithNoRoomSaysSo() async throws {
        let store = MemoryAgendaStore(Agenda(blocks: [block("a", 10, 24)])), notice = BlockNotice(store.read().blocks[0])
        let full = try await reply(store, { self.silent }).later(notice) {}
        XCTAssertEqual(full?.block("a")?.start, at(10)); XCTAssertEqual(store.read().block("a")?.start, at(10))
        store.update { $0.removeBlock("a") }; let gone = try await NoticeReply(store, now: { self.at(10) }, calendar, sync: { self.silent }).later(notice) {}; XCTAssertNil(gone, "no longer there: nothing to say")
    }
    /// No room on the phone, or the file held: it is said, so that the notice comes back, and neither the notices nor the Mac hear of a change there is not.
    func testWhatCannotBeKeptIsSaid() async {
        struct Full: Error {}
        final class Broken: AgendaStore { func read() throws -> Agenda { Agenda() }; func update(_ body: (inout Agenda) throws -> Void) throws -> Agenda { throw Full() } }
        var sent = 0, saved = 0; let reply = NoticeReply(Broken(), now: { self.at(10) }, calendar) { sent += 1; return Task {} }, notice = BlockNotice(block("a", 10, 11))
        do { _ = try await reply.later(notice) { saved += 1 }; XCTFail("taken for moved") } catch { XCTAssertTrue(error is Full) }
        XCTAssertEqual(sent, 0); do { try await reply.start(notice) { _ in saved += 1 }; XCTFail("taken for begun") } catch { XCTAssertTrue(error is Full) }
        XCTAssertEqual(sent, 1, "only what it asked first"); XCTAssertEqual(saved, 0)
    }
    /// Begun again from nothing, its block is not there: it is said, and the Mac is asked for the day. Taken away by him, there is nothing to say.
    func testABlockThatIsNotKnownYetIsSaid() async throws {
        let notice = BlockNotice(block("a", 10, 11)); var a = Agenda(); a.alone = true; let store = MemoryAgendaStore(a); var sent = 0, saved = 0
        let reply = NoticeReply(store, now: { self.at(10) }, calendar) { sent += 1; return Task {} }
        do { _ = try await reply.later(notice) { saved += 1 }; XCTFail("taken for moved") } catch { XCTAssertTrue(error is NoticeReply.Unknown) }
        do { try await reply.start(notice) { _ in saved += 1 }; XCTFail("taken for begun") } catch { XCTAssertTrue(error is NoticeReply.Unknown) }
        do { try await reply.settle(DueThing(id: "luz", task: true, moves: true), .done) { saved += 1 }; XCTFail("taken for done") } catch { XCTAssertTrue(error is NoticeReply.Unknown) }
        XCTAssertEqual(sent, 3); XCTAssertEqual(saved, 0); store.update { $0.blocks = [self.block("a", 10, 11)]; $0.removeBlock("a") }
        let full = try await reply.later(notice) { saved += 1 }; XCTAssertNil(full); XCTAssertEqual(saved, 1)
    }
    /// Begun late it pushes the next one, and one with no room stays under it: both are said in the app it opens.
    func testStartSaysWhatItMoved() async throws {
        func said(_ blocks: [Block], _ h: Double) async throws -> String? {
            let store = MemoryAgendaStore(Agenda(blocks: blocks)); var heard: String?
            try await NoticeReply(store, now: { self.at(h) }, calendar, sync: { Task {} }).start(BlockNotice(blocks[0])) { heard = $0 }; return heard
        }
        let late = try await said([block("a", 10, 11), block("b", 12.5, 13.5)], 12), quiet = try await said([block("a", 10, 11), block("b", 11, 12)], 10), full = try await said([block("a", 20, 21), block("b", 23, 24)], 22.5)
        XCTAssertEqual(late, "b pasa a las 13:00"); XCTAssertNil(quiet); XCTAssertEqual(full, "b no cabe y se queda a las 23:00")
    }
    /// It opens the app: what the Mac did meanwhile is respected, and a Mac that does not answer does not stop it.
    func testStartListensToTheMacForAMoment() async throws {
        let store = MemoryAgendaStore(Agenda(blocks: [block("a", 10, 11)])), notice = BlockNotice(store.read().blocks[0])
        try await reply(store, { self.silent }).start(notice) { _ in self.order.append("avisos") }
        XCTAssertNotNil(store.read().running(at: at(10))); XCTAssertEqual(order, ["al Mac con las 10", "avisos", "al Mac con las 10"])
        store.update { $0 = Agenda(blocks: [self.block("a", 10, 11)]) }
        try await reply(store, { Task { store.update { $0.move("a", to: self.at(12), now: self.at(10), self.calendar) } } }).start(notice) { _ in }
        XCTAssertNil(store.read().running(at: at(10)), "moved on the Mac")
    }
}
