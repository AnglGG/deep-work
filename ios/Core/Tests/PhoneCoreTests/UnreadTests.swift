import SyncDomain
import XCTest
@testable import PhoneCore

/// «No leído» y «vacío» nunca son lo mismo, y no poder leer nunca escribe.
@MainActor final class UnreadTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), manager = FileManager.default
    private var url: URL { folder.appendingPathComponent("agenda.json") }
    private var calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }()
    private var now: Date { Day(year: 2026, month: 12, day: 21).at(minutes: 11 * 60 + 42, calendar) }
    private func mode(_ mode: Int, _ url: URL) throws { try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
    override func tearDown() async throws { try? mode(0o700, folder); try? manager.removeItem(at: folder) }

    /// Without permission, as with the file still encrypted: the system refuses to open it.
    func testAFileThatCannotBeReadIsNeitherEmptyNorWrittenOver() throws {
        let store = FileAgendaStore(url: url), sample = Agenda.sample(now: now, calendar)
        try store.update { $0 = sample }
        let kept = try Data(contentsOf: url); try mode(0, url)
        XCTAssertThrowsError(try store.read()); XCTAssertThrowsError(try store.opened(now: now, calendar))
        XCTAssertEqual(Glance(try? store.read(), at: now, calendar), .unread)
        // The app, «Pausar» and «Terminar», and Siri.
        XCTAssertThrowsError(try store.update { $0.settle(now: now, calendar) }); XCTAssertThrowsError(try store.update { $0.pause(now: now, calendar) })
        XCTAssertThrowsError(try store.update { $0.finish(now: now, calendar) }); XCTAssertThrowsError(try store.update { $0.tasks.append(TaskEntry(title: "Comprar pan")) })
        try mode(0o600, url); XCTAssertEqual(try Data(contentsOf: url), kept); XCTAssertEqual(try manager.contentsOfDirectory(atPath: folder.path).sorted(), ["agenda.json", "agenda.json.lock"])
    }
    /// The notices there are stay, nothing new is owed, and a button of theirs says that it was not kept.
    func testTheNoticesOfAFileThatCannotBeReadStay() async throws {
        final class Centre: NoticeCentre {
            var pending: [NoticeRecord] = [], touched = 0
            func waiting() async -> [NoticeRecord] { pending }
            func given() async -> [NoticeRecord] { [] }
            func add(_ n: PlannedNotice, now: Date) async throws { touched += 1; pending.append(NoticeRecord(id: n.id, title: n.title, body: n.body, buttons: n.buttons, block: n.block, things: n.things.map(\.id), next: n.at)) }
            func correct(_ n: PlannedNotice) async { touched += 1 }
            func lift(_ id: String) async { touched += 1 }
            func cancel(_ ids: [String]) { touched += ids.count; pending.removeAll { ids.contains($0.id) } }
            func withdraw(_ ids: [String]) { touched += ids.count }
        }
        let store = FileAgendaStore(url: url), suite = UUID().uuidString, centre = Centre(), memory = NoticeMemory(UserDefaults(suiteName: suite)), desk = NoticeDesk(centre, memory: memory); defer { UserDefaults().removePersistentDomain(forName: suite) }
        try store.update { $0 = .sample(now: now, calendar) }; await desk.place(store, now: now, calendar, counts: true)
        let there = centre.pending, asked = centre.touched, notice = there.first { $0.block?.join == nil && $0.block != nil }!.block!; XCTAssertGreaterThan(asked, 3)
        try mode(0, url); await desk.place(store, now: now, calendar, counts: true); XCTAssertEqual(centre.pending, there); XCTAssertEqual(centre.touched, asked); XCTAssertEqual(memory.owed, []); XCTAssertEqual(desk.refusals, 0)
        var saved = 0; let reply = NoticeReply(store, now: { [now] in now }, calendar) { Task {} }
        do { _ = try await reply.later(notice) { saved += 1 }; XCTFail("taken for moved") } catch {}
        do { try await reply.start(notice) { _ in saved += 1 }; XCTFail("taken for begun") } catch {}
        XCTAssertEqual(saved, 0)
        // Read again, it goes on from there.
        try mode(0o600, url); await desk.place(store, now: now, calendar, counts: true); XCTAssertEqual(centre.touched, asked); XCTAssertNil(try store.read().block(notice.id)?.work)
    }
    /// A file begun again by the version he has now, that says `lost` and knows of no `alone`: the first time this one looks, the notices there are stay.
    func testTheNoticesOfAFileBegunAgainByAnOlderVersionStay() async throws {
        let store = FileAgendaStore(url: url); try store.update { $0 = Agenda(tasks: [TaskEntry(id: "pan", title: "Comprar pan")]); $0.lost = true }
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("alone")); XCTAssertEqual(try store.read().alone, true)
        XCTAssertEqual(Glance(try store.read(), at: now, calendar), .alone)
        let phone = try Connection(store: store, transport: MemorySyncTransport(), folder: folder.appendingPathComponent("Sync"), calendar: calendar) { [now] in now }
        try store.update { $0.tasks.append(TaskEntry(id: "sal", title: "Comprar sal")) }; await phone.sync(); let read = try store.read(); XCTAssertNil(read.lost); XCTAssertEqual(read.alone, true, "also after the first pass, that brought nothing"); XCTAssertFalse(read.knows("aviso de antes")); XCTAssertTrue(read.knows("pan"))
    }
    /// A folder that takes no more files, as a full disk: the block that ended is closed on the screen, and the file stays whole.
    func testWithoutRoomToWriteItIsStillRead() throws {
        let store = FileAgendaStore(url: url), sample = Agenda.sample(now: now, calendar), night = now.addingTimeInterval(9 * 3600)
        try store.update { $0 = sample }
        let kept = try Data(contentsOf: url); try mode(0o500, folder)
        XCTAssertThrowsError(try store.update { $0.settle(now: night, calendar) })
        let shown = try store.opened(now: night, calendar)
        XCTAssertEqual(shown.tasks, sample.tasks); XCTAssertNil(shown.running(at: night)); XCTAssertNotEqual(shown.blocks, sample.blocks)
        XCTAssertEqual(try Data(contentsOf: url), kept)
    }
    /// Damaged: set aside, and what begins again says that it does not know.
    func testADamagedFileDoesNotSayThatNothingIsLeft() throws {
        let store = FileAgendaStore(url: url)
        try store.update { $0 = .sample(now: now, calendar) }; try Data("{".utf8).write(to: url)
        XCTAssertEqual(Glance(try? store.read(), at: now, calendar), .alone)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: folder.path).filter { $0.contains("ilegible") }.count, 1)
    }
    /// Until the Mac's day arrives, what was written here does not make the list whole; its picture does, also an empty one.
    func testOnlyTheMacsPictureMakesNothingTrue() async throws {
        let store = FileAgendaStore(url: url), transport = MemorySyncTransport()
        let phone = try Connection(store: store, transport: transport, folder: folder.appendingPathComponent("Sync"), calendar: calendar) { [now] in now }
        XCTAssertNotNil(phone.trouble, "said before the first sync")
        XCTAssertEqual(Glance(try store.read(), at: now, calendar), .alone)
        try store.update { $0.tasks.append(TaskEntry(id: "a", title: "Comprar pan")) }; await phone.sync(); try store.update { $0.complete("a", true) }; await phone.sync()
        XCTAssertNil(try store.read().lost); XCTAssertEqual(Glance(try store.read(), at: now, calendar), .alone)
        XCTAssertFalse(try store.read().over("en marcha", at: now), "its card on the lock screen stays: nobody has said that it ended")
        // Another one begun here meanwhile: its card would end that one.
        var other = try store.read(), begun = Block(title: "Leer", start: now, end: now.addingTimeInterval(3600)); begun.work = Work(start: now); other.blocks.append(begun)
        XCTAssertTrue(other.over("en marcha", at: now)); XCTAssertFalse(other.over(begun.id, at: now))
        let day = Day(now, calendar), picture = SyncPicture(days: SyncSpan(start: day.start(calendar), end: day.end(calendar)))
        try await transport.publish(SyncCoding.encode(SyncPhoto(log: 1, number: 1, takenAt: now, picture: picture, answers: [])))
        await phone.sync()
        XCTAssertEqual(Glance(try store.read(), at: now, calendar), .free(pending: 0)); XCTAssertNil(phone.trouble)
        XCTAssertTrue(try store.read().over("en marcha", at: now), "the Mac does not have it either")
    }
    func testWhatAWidgetSays() {
        let sample = Agenda.sample(now: now, calendar), block = sample.running(at: now)!
        guard case .now(block, let next?) = Glance(sample, at: now, calendar) else { return XCTFail("the running block") }
        XCTAssertGreaterThanOrEqual(next.start, block.end)
        var alone = Agenda(blocks: [next]); alone.alone = true
        XCTAssertEqual(Glance(alone, at: now, calendar), .next(next), "what was written here is known")
        XCTAssertEqual(Glance(Agenda(tasks: [TaskEntry(title: "Comprar pan")]), at: now, calendar), .free(pending: 1))
    }
}
