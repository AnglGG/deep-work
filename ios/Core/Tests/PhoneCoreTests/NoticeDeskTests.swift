import SyncDomain
import XCTest
@testable import PhoneCore

/// iOS's notification centre in memory. It can say it is allowed and refuse them all, as the real one has done.
@MainActor private final class Centre: NoticeCentre {
    struct Refused: Error {}
    var pending: [NoticeRecord] = [], list: [NoticeRecord] = [], sounded: [String] = [], corrected: [String] = [], refuses: (PlannedNotice) -> Bool = { _ in false }, asked = 0, most = 0
    func waiting() async -> [NoticeRecord] { pending }
    func given() async -> [NoticeRecord] { list }
    func add(_ n: PlannedNotice, now: Date) async throws {
        asked += 1; if refuses(n) { throw Refused() }
        pending.removeAll { $0.id == n.id }; pending.append(Self.record(n)); most = max(most, pending.count)
    }
    private static func record(_ n: PlannedNotice) -> NoticeRecord { NoticeRecord(id: n.id, title: n.title, body: n.body, buttons: n.buttons, block: n.block, things: n.things.map(\.id), next: n.at) }
    func correct(_ n: PlannedNotice) async { withdraw([n.id]); list.append(Self.record(n)); corrected.append(n.title) }
    func lift(_ id: String) async { if let n = list.first(where: { $0.id == id }) { withdraw([id]); list.append(n) } }
    func cancel(_ ids: [String]) { pending.removeAll { ids.contains($0.id) } }
    func withdraw(_ ids: [String]) { list.removeAll { ids.contains($0.id) } }
    func pass(_ now: Date) { for n in pending where n.next! <= now { cancel([n.id]); list.append(n); sounded.append(n.title) } }
}

@MainActor final class NoticeDeskTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    private let today = Day(year: 2026, month: 12, day: 21), suite = UUID().uuidString
    private var centre: Centre!, memory: NoticeMemory!, desk: NoticeDesk!
    override func setUp() async throws {
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        centre = Centre(); memory = NoticeMemory(UserDefaults(suiteName: suite)); desk = NoticeDesk(centre, memory: memory)
    }
    override func tearDown() async throws { UserDefaults().removePersistentDomain(forName: suite) }
    private func at(_ h: Double) -> Date { today.start(calendar).addingTimeInterval((h * 3600).rounded()) }
    private func block(_ id: String, _ from: Double, _ to: Double) -> Block { Block(id: id, title: id, start: at(from), end: at(to)) }
    /// Without the dates that everybody knows, that have their own tests.
    private func plain(_ a: Agenda) -> Agenda { a.plain }
    private func place(_ a: Agenda, _ h: Double, counts: Bool = true) async { centre.pass(at(h)); await desk.place(plain(a), now: at(h), calendar, counts: counts) }

    /// «Compartir» does not see the contacts, the evening before one of them: it is said the next morning, and only once.
    func testSharedTheEveningBeforeAContact() async {
        func look(_ h: Double, _ seen: Bool) async { var a = plain(Agenda()); a.people = seen ? Person.reminders([Person(id: "A1B2", name: "Marta Ruiz", month: 1, day: 1)], now: at(h), calendar) : nil; centre.pass(at(h)); await desk.place(a, now: at(h), calendar, counts: true) }
        await look(10, true); XCTAssertEqual(centre.pending.compactMap(\.next).min(), NoticePlan.nine(today.adding(1, calendar), calendar)); await look(20, false); await look(24 + 9.5, true); await look(24 + 20, true); await look(48 + 10, true); await look(72 + 10, true)
        XCTAssertEqual(centre.sounded, ["Marta Ruiz cumple el viernes 1 de enero"])
    }
    /// Said as a contact, and then the calendar brings it: «Compartir», that does not see the contacts, does not take it for a new one.
    func testSharedAfterTheCalendarBringsAContact() async {
        func look(_ h: Double, _ seen: Bool, _ told: Bool) async {
            var a = plain(Agenda()); a.further = told ? [Reminder(id: "m", title: "Cumpleaños de Marta", day: Day(year: 1990, month: 12, day: 30), yearly: true)] : []
            a.people = seen ? Person.reminders([Person(id: "A1B2", name: "Marta Ruiz", month: 12, day: 30)], now: at(h), calendar) : nil; centre.pass(at(h)); await desk.place(a, now: at(h), calendar, counts: true)
        }
        await look(8, true, false); await look(10, true, false); await look(12, true, true); await look(20, false, true); await look(24 + 10, false, true); await look(48 + 10, true, true)
        XCTAssertEqual(centre.sounded, ["Marta Ruiz cumple el miércoles 30"])
    }
    /// The birthdays of his contacts: said ten days before and that day, taken away when he takes the permission away, and left as they are when they cannot be read. In all
    /// that is kept, of each one there is a mark and nothing else.
    func testContactsAreSaidAndNeverKept() async throws {
        let list = [Person(id: "A1B2", name: "Marta Ruiz", month: 12, day: 28), Person(id: "C3D4", name: "Luis", month: 12, day: 22), Person(id: "E5F6", name: "Eva", month: 7, day: 1)]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite); defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("agenda.json"), store = FileAgendaStore(url: url)
        _ = try store.update { $0 = Agenda(tasks: [TaskEntry(id: "luz", title: "Luz", due: self.today.adding(1, self.calendar))]); $0.answers = ["navidad": .never, "reyes": .never, "san-valentin": .never, "dia-del-padre": .never, "dia-de-la-madre": .never] }
        func look(_ h: Double, _ people: [Person]?) async { centre.pass(at(h)); await desk.place(store, people: people.map { Person.reminders($0, now: self.at(h), self.calendar) }, now: at(h), calendar, counts: true) }
        await look(8, list); XCTAssertEqual(Set(centre.pending.map(\.title)), ["Marta Ruiz cumple el lunes 28", "Hoy: 2 cosas", "Hoy cumple Marta Ruiz", "Hoy cumple Luis"], "Eva is in summer; Luis, next year too"); XCTAssertEqual(centre.pending.first { $0.title == "Hoy: 2 cosas" }?.body, "Cumpleaños de Luis\nLuz")
        await look(9.1, list); XCTAssertEqual(centre.sounded, ["Marta Ruiz cumple el lunes 28"]); let there = centre.pending, given = centre.list
        // «Compartir», or a phone just turned on: they cannot be read, and nothing of theirs moves.
        await look(9.2, nil); XCTAssertEqual(centre.pending, there); XCTAssertEqual(centre.list, given)
        // The button, with the app closed.
        var agenda = try store.read(); agenda.people = Person.reminders(list, now: at(9.3), calendar); let row = try XCTUnwrap(agenda.asking(now: at(9.3), calendar).first { $0.title.hasPrefix("Marta") })
        _ = try store.update { $0.answer(row.offer, .done, now: self.at(9.3), self.calendar) }; await look(9.3, list); XCTAssertEqual(centre.list, []); XCTAssertEqual(centre.sounded.count, 1)
        // The permission taken away in Ajustes.
        await look(9.4, []); XCTAssertEqual(centre.pending.map(\.title), ["Luz"])
        await look(9.5, list); agenda.tasks[0].title = "Luz y gas"; _ = try store.update { $0 = agenda }
        let kept = try String(contentsOf: url, encoding: .utf8) + "\(UserDefaults().persistentDomain(forName: suite) ?? [:])"; XCTAssertTrue(kept.contains("Luz y gas")); XCTAssertTrue(kept.contains("contacto-"))
        for word in ["Marta", "Ruiz", "Luis", "Eva", "A1B2", "C3D4", "12-28", "Cumple", "people"] { XCTAssertFalse(kept.contains(word), word) }
    }
    func testLookingAgainAsksForNothing() async {
        let a = Agenda(tasks: [TaskEntry(id: "t", title: "Luz", due: today.adding(1, calendar))], blocks: [block("a", 10, 11), block("b", 11, 12)])
        await place(a, 8); XCTAssertEqual(centre.asked, 3); await place(a, 8.1); await place(a, 9.9); await place(a, 10.2); await place(a, 10.3)
        XCTAssertEqual(centre.asked, 3); XCTAssertEqual(centre.sounded, ["a"]); XCTAssertEqual(centre.list.map(\.title), ["a"])
        // Coming out at this very moment: it would sound twice.
        for i in centre.pending.indices { centre.pending[i].next = nil }; await desk.place(plain(a), now: at(11), calendar, counts: true); XCTAssertEqual(centre.asked, 3)
    }
    func testBegunMovedAndDeletedAreTakenAway() async {
        var a = Agenda(blocks: [block("a", 10, 11), block("b", 12, 13), block("c", 14, 15)]); await place(a, 8); await place(a, 10.1); XCTAssertEqual(centre.list.map(\.title), ["a"])
        a.start("a", now: at(10.2), calendar); a.move("b", to: at(12.5), now: at(10.2), calendar); a.removeBlock("c"); await place(a, 10.2)
        XCTAssertEqual(centre.list, []); XCTAssertEqual(centre.pending.map(\.next), [at(12.5)])
    }
    /// A file that began again from nothing knows only what is written since: that is what it may take away. The Mac's day says the rest.
    func testAFileThatBeganAgainTakesNothingAway() async {
        let luz = TaskEntry(id: "luz", title: "Luz", due: today.adding(1, calendar)); await place(Agenda(tasks: [luz], blocks: [block("a", 10, 11), block("b", 12, 13)]), 8); let there = centre.pending; XCTAssertEqual(there.count, 3)
        memory.owe([BlockNotice(block("d", 15, 16)).key]); var a = Agenda(); a.lost = true; a.alone = true; await place(a, 8.1); XCTAssertEqual(centre.pending, there); XCTAssertEqual(memory.owed.count, 1, "still owed")
        a.lost = nil; await place(a, 10.1); XCTAssertEqual(centre.list.map(\.title), ["a"], "given, it stays too")
        // What he writes and takes away there is known.
        a.blocks = [block("c", 14, 15)]; a.tasks = [TaskEntry(id: "gas", title: "Gas", due: today.adding(2, calendar)), TaskEntry(id: "sal", title: "Sal", due: today.adding(1, calendar))]; await place(a, 10.2)
        XCTAssertEqual(centre.pending.count, 4); XCTAssertEqual(centre.pending.first { $0.title == "Luz" }?.things, ["luz"], "the list of that day waits for the Mac's")
        a.move("c", to: at(16), now: at(10.2), calendar); await place(a, 10.3); XCTAssertEqual(centre.pending.filter { $0.title == "c" }.map(\.next), [at(16)])
        a.removeBlock("c"); a.complete("gas", true); await place(a, 10.4); XCTAssertEqual(Set(centre.pending.map(\.title)), ["Luz", "b"])
        // The Mac's day arrives, without «b».
        await place(Agenda(tasks: [luz]), 10.5); XCTAssertEqual(centre.pending.map(\.title), ["Luz"]); XCTAssertEqual(centre.list, []); XCTAssertEqual(memory.owed, [])
    }
    /// Nine o'clock's list, given: what is done or put off, here or on the Mac, leaves it without a sound.
    func testTheListOfTheDayFollows() async {
        var a = Agenda(tasks: ["Luz", "Gas", "Agua"].map { TaskEntry(id: $0, title: $0, due: today) }); await place(a, 8); await place(a, 9.1); await place(a, 9.2)
        XCTAssertEqual(centre.list.map(\.title), ["Hoy: 3 cosas"]); XCTAssertEqual(centre.corrected, [], "nothing has changed")
        a.complete("Luz", true); await place(a, 10); XCTAssertEqual(centre.list.map(\.body), ["Gas\nAgua"]); a.setDue("Gas", today.adding(1, calendar)); await place(a, 10.1); XCTAssertEqual(centre.list.map(\.title), ["Agua"])
        a.tasks.append(TaskEntry(id: "Pan", title: "Pan", due: today)); await place(a, 10.2); XCTAssertEqual(centre.list.map(\.title), ["Agua"], "what he writes later is not news")
        a.removeTask("Agua"); await place(a, 10.3); XCTAssertEqual(centre.list, []); XCTAssertEqual(centre.sounded, ["Hoy: 3 cosas"], "once")
    }
    /// iOS puts on top what comes last, and what is put right. The block's is the one he can press.
    func testTheListNeverHidesTheBlock() async {
        var a = Agenda(tasks: ["Luz", "Gas"].map { TaskEntry(id: $0, title: $0, due: today) }, blocks: [block("a", 9, 10), block("b", 9.25, 10)]); await place(a, 8)
        XCTAssertEqual(centre.pending.sorted { $0.next! < $1.next! }.map(\.title), ["Hoy: 2 cosas", "a", "b"]); await place(a, 9.3)
        a.complete("Luz", true); await place(a, 9.4); XCTAssertEqual(centre.list.map(\.title), ["Gas", "a", "b"]); XCTAssertEqual(centre.sounded.count, 3, "and nothing sounds again")
        a.start("a", now: at(9.5), calendar); a.complete("Gas", true); await place(a, 9.5); XCTAssertFalse(centre.list.contains { ["Gas", "a"].contains($0.title) }, "one that is no longer so is not lifted")
    }
    /// Given with «Mañana», and then the Mac says that it repeats: pressed, it would do nothing.
    func testItsButtonsFollowToo() async {
        var a = Agenda(tasks: [TaskEntry(id: "Luz", title: "Luz", due: today)]); await place(a, 8); await place(a, 9.1); XCTAssertEqual(centre.list.map(\.buttons), ["vence"])
        a.tasks[0].repeats = true; await place(a, 9.2); XCTAssertEqual(centre.list.map(\.buttons), ["entrega"]); XCTAssertEqual(centre.sounded, ["Luz"])
    }
    /// The only thing of the day done, what the list said of another day stays: it was said once.
    func testALineOfAnotherDayStaysInTheList() async {
        var a = Agenda(tasks: ["2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21"].map { TaskEntry(id: $0, title: "Tarea \($0.suffix(2))", due: Day($0)!) }); a.further = [Reminder(id: "m", title: "Cumpleaños de Marta", day: Day("1990-12-31")!, yearly: true)]
        a.answers = ["navidad": .never, "reyes": .never]; await place(a, 8); await place(a, 9.1); XCTAssertEqual(centre.list.map(\.body), ["Tarea 21\nMarta cumple el jueves 31"])
        a.complete("2026-12-21", true); await place(a, 10); XCTAssertEqual(centre.list.map(\.title), ["Marta cumple el jueves 31"]); XCTAssertEqual(centre.sounded.count, 1); await place(a, 10.5); XCTAssertEqual(centre.list.count, 1)
    }
    /// Asked two years and never answered, it is not asked again: what is remembered of the notices says so, whatever the years.
    func testTwoYearsWithoutAnAnswerAreForGood() async {
        var a = Agenda(); a.further = []; var years: [Int] = []
        for year in 2027...2034 { for n in 0..<20 {
            let now = Day(year: year, month: 1, day: 28).adding(n, calendar).at(minutes: 480, calendar), before = centre.sounded.count
            await desk.place(a, now: now, calendar, counts: true); centre.pass(now.addingTimeInterval(7200)); if centre.sounded.dropFirst(before).contains(where: { $0.hasPrefix("San Valentín") }) { years.append(year) }
        } }
        XCTAssertEqual(years, [2027, 2028])
    }
    /// Done or put off on the Mac: the photo no longer brings it for today, and what was given goes.
    func testWhatIsSettledOnTheMacGoes() async {
        func photo(_ tasks: [SyncTask]) -> Agenda { Connection.agenda(SyncPicture(days: SyncSpan(start: at(0), end: at(24)), tasks: tasks), over: Agenda(), now: at(8), calendar) }
        let due = SyncDue(day: "2026-12-21"), luz = SyncTask(id: "luz", title: "Luz", due: due), gas = SyncTask(id: "gas", title: "Gas", due: due)
        await place(photo([luz, gas]), 8); await place(photo([luz, gas]), 9.1); XCTAssertEqual(centre.list.map(\.title), ["Hoy: 2 cosas"])
        await place(photo([gas]), 9.5); XCTAssertEqual(centre.list.map(\.title), ["Gas"]); await place(photo([SyncTask(id: "gas", title: "Gas", due: SyncDue(day: "2026-12-22"))]), 9.6)
        XCTAssertEqual(centre.list, []); XCTAssertEqual(centre.sounded, ["Hoy: 2 cosas"])
    }
    /// The same words of other things: its buttons and its corrections would be of the ones that went.
    func testAnotherTaskOfTheSameNameIsAnotherNotice() async {
        await place(Agenda(tasks: [TaskEntry(id: "1", title: "Luz", due: today)]), 8); await place(Agenda(tasks: [TaskEntry(id: "2", title: "Luz", due: today)]), 8.1); XCTAssertEqual(centre.pending.map(\.things), [["2"]])
    }
    /// Refused: nobody takes it for given, and it is there as soon as iOS accepts it.
    func testWhatIOSRefusesIsAskedForAgain() async {
        let a = Agenda(blocks: [block("a", 10, 11), block("b", 11, 12)]); centre.refuses = { _ in true }
        await place(a, 8); XCTAssertEqual(centre.pending, []); XCTAssertEqual(memory.known, [], "not remembered")
        await place(a, 8.1); XCTAssertEqual(centre.asked, 4)
        // Only one of them: the other is not taken for done.
        centre.refuses = { $0.title == "b" }; await place(a, 8.2); XCTAssertEqual(centre.pending.map(\.title), ["a"]); XCTAssertEqual(memory.known.count, 1)
        centre.refuses = { _ in false }; await place(a, 8.3); XCTAssertEqual(centre.pending.map(\.title), ["a", "b"]); await place(a, 11.1); XCTAssertEqual(centre.sounded, ["a", "b"])
    }
    /// The new one refused: the old one goes all the same if it is no longer so, and stays if it is.
    func testANewHourRefusedNeverLeavesAFalseOne() async {
        var a = Agenda(blocks: [block("a", 10, 11), block("b", 14, 15)]); await place(a, 8); let b = centre.pending.first { $0.title == "b" }; centre.refuses = { _ in true }
        a.move("a", to: at(12), now: at(8), calendar); a.mac = [MacNotice(block: "b", start: at(14), given: false)]; await place(a, 8.1)
        XCTAssertEqual(centre.pending, [b!], "ten o'clock's is gone; the other, still true, keeps its hour")
        a.blocks[1].title = "Otro nombre"; await place(a, 8.2); XCTAssertEqual(centre.pending, [])
    }
    /// Put off, and the new date refused: tomorrow it would say «Es para hoy». And a block that waits for the end of a session.
    func testAnOldTimeThatWouldBeFalseGoesToo() async {
        var a = Agenda(tasks: [TaskEntry(id: "luz", title: "Pagar la luz", due: today.adding(1, calendar))], blocks: [block("a", 10, 12)]); await place(a, 8); XCTAssertEqual(centre.pending.count, 2)
        centre.refuses = { _ in true }; a.setDue("luz", today.adding(4, calendar)); await place(a, 8.1); XCTAssertEqual(centre.pending.map(\.title), ["a"])
        a.macWorksUntil = at(11); await place(a, 8.2); XCTAssertEqual(centre.pending, [], "at ten he will be working")
        centre.refuses = { _ in false }; await place(a, 8.3); XCTAssertEqual(centre.pending.map(\.next), [at(11), NoticePlan.nine(today.adding(4, calendar), calendar)])
    }
    /// Block «a», from ten to twelve: what stays, what goes on being asked for (the hour of its block) and whether it counts as a failure. `old`: the one iOS already had.
    private func row(_ what: String, old: Double? = nil, owed: Bool = false, now: Double, refuses: Bool = false, stays: Date?, owes: Double? = nil, fails: Bool = false, line: UInt = #line, _ change: (inout Agenda) -> Void = { _ in }) async {
        let name = UUID().uuidString, centre = Centre(), memory = NoticeMemory(UserDefaults(suiteName: name)), desk = NoticeDesk(centre, memory: memory); defer { UserDefaults().removePersistentDomain(forName: name) }
        var a = Agenda(blocks: [block("a", 10, 12)]); let first = BlockNotice(a.blocks[0])
        if let old { centre.pending = [NoticeRecord(id: first.key, title: "a", body: "10:00 – 12:00", buttons: "bloque", block: first, next: at(old))] }
        if owed { memory.owe([first.key]) }
        change(&a); centre.refuses = { _ in refuses }; await desk.place(plain(a), now: at(now), calendar, counts: true)
        XCTAssertEqual(centre.pending.map(\.next), stays == nil ? [] : [stays], what, line: line); XCTAssertEqual(desk.refusals, fails ? 1 : 0, what, line: line)
        XCTAssertEqual(memory.owed, owes.map { [BlockNotice(block("a", $0, $0 + 2)).key] } ?? [], what, line: line)
    }
    func testEveryCase() async {
        func session(_ until: Double) -> (inout Agenda) -> Void { { $0.macWorksUntil = self.at(until) } }
        let moved: (inout Agenda) -> Void = { $0.blocks[0].start = self.at(14); $0.blocks[0].end = self.at(16) }, renamed: (inout Agenda) -> Void = { $0.blocks[0].title = "z" }
        func soon(_ h: Double) -> Date { at(h).addingTimeInterval(1) }
        // Before its hour.
        await row("new, taken", now: 9, stays: at(10))
        await row("new, refused", now: 9, refuses: true, stays: nil, owes: 10, fails: true)
        await row("there, nothing changes", old: 10, now: 9, stays: at(10)); await row("there, iOS refusing", old: 10, now: 9, refuses: true, stays: at(10))
        await row("moved, taken", old: 10, now: 9, stays: at(14), moved); await row("moved, refused", old: 10, now: 9, refuses: true, stays: nil, owes: 14, fails: true, moved)
        await row("renamed, taken", old: 10, now: 9, stays: at(10), renamed); await row("renamed, refused", old: 10, now: 9, refuses: true, stays: nil, owes: 10, fails: true, renamed)
        await row("waits for a session, taken", old: 10, now: 9, stays: at(11), session(11)); await row("waits for a session, refused", old: 10, now: 9, refuses: true, stays: nil, owes: 10, fails: true, session(11))
        await row("the Mac keeps it, taken", old: 10, now: 9, stays: at(10).addingTimeInterval(120)) { $0.mac = [MacNotice(block: "a", start: self.at(10), given: false)] }
        await row("the Mac keeps it, refused", old: 10, now: 9, refuses: true, stays: at(10)) { $0.mac = [MacNotice(block: "a", start: self.at(10), given: false)] }
        await row("the Mac gave it", old: 10, now: 9.99, stays: nil) { $0.mac = [MacNotice(block: "a", start: self.at(10), given: true)] }
        await row("deleted", old: 10, now: 9, stays: nil) { $0.blocks = [] }; await row("begun", old: 10, now: 9.9, stays: nil) { $0.start("a", now: self.at(9.9), self.calendar) }
        await row("a session covers it whole", old: 10, now: 9, stays: nil, owes: 10, session(13))
        await row("new, a session covers it whole", now: 9, stays: nil, owes: 10, session(13)); await row("new, covered, and the Mac gave it", now: 9, stays: nil) { $0.macWorksUntil = self.at(13); $0.mac = [MacNotice(block: "a", start: self.at(10), given: true)] }
        // Its hour gone by.
        await row("nobody heard of it in time", now: 10.5, stays: nil)
        await row("the session ends before, taken", old: 11, now: 10 + 1 / 3.0, stays: soon(10 + 1 / 3.0)); await row("the session ends before, refused: late, but it comes", old: 11, now: 10 + 1 / 3.0, refuses: true, stays: at(11))
        await row("the session goes on, taken", old: 11, now: 10.5, stays: at(11.5), session(11.5)); await row("the session goes on, refused", old: 11, now: 10.5, refuses: true, stays: nil, owes: 10, fails: true, session(11.5))
        await row("owed, taken", owed: true, now: 10.5, stays: soon(10.5)); await row("owed, refused again", owed: true, now: 10.5, refuses: true, stays: nil, owes: 10, fails: true)
        await row("owed, and working", owed: true, now: 10.5, stays: at(11), session(11)); await row("owed, moved", owed: true, now: 10.5, stays: at(14), moved)
        await row("owed, moved and refused", owed: true, now: 10.5, refuses: true, stays: nil, owes: 14, fails: true, moved)
        await row("owed, begun", owed: true, now: 10.5, stays: nil) { $0.start("a", now: self.at(10.4), self.calendar) }; await row("owed, deleted", owed: true, now: 10.5, stays: nil) { $0.blocks = [] }
        await row("owed, over", owed: true, now: 12.5, stays: nil); await row("owed, the Mac gave it", owed: true, now: 10.5, stays: nil) { $0.mac = [MacNotice(block: "a", start: self.at(10), given: true)] }
    }
    /// Refused at the very moment it was due, and accepted later: it comes, once.
    func testARefusedOneComesWhenIOSAcceptsIt() async {
        var a = Agenda(blocks: [block("a", 10, 12)]); a.macWorksUntil = at(11); await place(a, 9)
        centre.refuses = { _ in true }; a.macWorksUntil = at(11.5); await place(a, 10.5); await place(a, 11.6); XCTAssertEqual(centre.sounded, [])
        centre.refuses = { _ in false }; a.macWorksUntil = nil; await place(a, 11.7); await place(a, 11.8); await place(a, 11.9); XCTAssertEqual(centre.sounded, ["a"]); XCTAssertEqual(memory.owed, [])
    }
    /// A birthday months ahead, already there, says nothing of today's.
    func testAFarOneDoesNotHideTheFailure() async {
        var a = Agenda(reminders: [Reminder(id: "m", title: "Cumpleaños de Marta", day: Day(year: 1990, month: 3, day: 9), yearly: true)]); await place(a, 8); XCTAssertFalse(centre.pending.isEmpty)
        centre.refuses = { _ in true }; a.blocks = [block("a", 10, 11), block("b", 11, 12)]; await place(a, 8.1); XCTAssertTrue(desk.again); await place(a, 8.2); XCTAssertEqual(desk.refusals, 2)
    }
    /// Ten o'clock's was there from before; what he puts now is refused. He hears of it now, not once ten has gone by.
    func testTheNextOneAlreadyThereDoesNotHideTheFailure() async {
        var a = Agenda(blocks: [block("a", 10, 11)]); await place(a, 8); centre.refuses = { _ in true }
        a.blocks.append(block("b", 11, 12)); await place(a, 8.1); XCTAssertTrue(desk.again); await place(a, 8.2); XCTAssertEqual(desk.refusals, 2)
        centre.refuses = { _ in false }; await place(a, 8.3); XCTAssertEqual(desk.refusals, 0); XCTAssertEqual(centre.pending.map(\.title), ["a", "b"])
    }
    /// Opened from nothing: one that iOS will not have, with the others there, is still a matter of its own.
    func testOneOddRefusalSaysNothingAfterOpeningAgain() async {
        let a = Agenda(blocks: [block("a", 10, 11), block("b", 11, 12)]); centre.refuses = { $0.title == "b" }; await place(a, 8)
        desk = NoticeDesk(centre, memory: NoticeMemory(UserDefaults(suiteName: suite))); await place(a, 8.1); await place(a, 8.2); XCTAssertEqual(desk.refusals, 0); XCTAssertEqual(centre.pending.map(\.title), ["a"])
    }
    /// The version he has now left one for each thing: they go in the same pass that puts the day's.
    func testThoseOfTheOlderVersionGiveWay() async {
        let a = Agenda(tasks: [TaskEntry(id: "luz", title: "Luz", due: today), TaskEntry(id: "gas", title: "Gas", due: today)], reminders: [Reminder(id: "m", title: "Cumpleaños de Marta", day: Day(year: 1990, month: 12, day: 21), yearly: true)])
        centre.pending = [("vence-luz", "Luz"), ("vence-gas", "Gas"), ("m-2026-12-21", "Hoy cumple Marta")].map { NoticeRecord(id: $0.0, title: $0.1, body: "Es para hoy", buttons: "", next: at(9)) }
        await desk.place(plain(a), now: at(8), calendar, counts: true); XCTAssertEqual(centre.pending.filter { $0.next == NoticePlan.nine(today, calendar) }.map(\.id), ["hoy-2026-12-21"]); await place(a, 9.1); XCTAssertEqual(centre.sounded, ["Hoy: 3 cosas"])
    }
    /// The new one is there before the old one goes, without ever asking for more than iOS keeps.
    func testNeverMoreThanIOSKeeps() async {
        var a = Agenda(blocks: (0..<80).map { block("\($0)", 10 + Double($0) * 3, 11 + Double($0) * 3) }); await place(a, 8); XCTAssertEqual(centre.pending.count, 64)
        for i in 0..<10 { a.blocks[i].start += 900; a.blocks[i].end += 900 }; await place(a, 8.1); XCTAssertEqual(centre.pending.count, 64); XCTAssertLessThanOrEqual(centre.most, 64)
    }
    /// «Los avisos no están saliendo.»: twice in a row, looking at the app; gone when one is accepted, or when he turns them off.
    func testItIsNoticedWhenTheyAreRefusedAgainAndAgain() async {
        let a = Agenda(blocks: [block("a", 10, 11), block("b", 11, 12)]); centre.refuses = { _ in true }
        await place(a, 8, counts: false); await place(a, 8.1, counts: false); XCTAssertEqual(desk.refusals, 0, "in the background it may be passing")
        await place(a, 8.2); XCTAssertEqual(desk.refusals, 1); XCTAssertTrue(desk.again, "once more in a moment")
        await place(a, 8.2 + 1 / 3600.0); XCTAssertEqual(desk.refusals, 1, "opening the app looks twice in a second"); XCTAssertTrue(desk.again)
        await place(a, 8.21, counts: false); XCTAssertEqual(desk.refusals, 1); XCTAssertFalse(desk.again, "locked meanwhile: no going round and round")
        await place(a, 8.3); XCTAssertEqual(desk.refusals, 2); XCTAssertFalse(desk.again)
        centre.refuses = { $0.title == "b" }; await place(a, 8.4); XCTAssertEqual(desk.refusals, 0, "one is enough")
        await place(a, 8.5); await place(a, 8.6); XCTAssertEqual(desk.refusals, 0, "the next one is there: the other is asked for again, and nothing is said"); XCTAssertEqual(centre.asked, 16)
        // The other way round, the one missing is the next to come.
        centre.pending = []; centre.refuses = { $0.title == "a" }; await place(a, 8.7); XCTAssertEqual(desk.refusals, 0, "one was taken"); await place(a, 8.8); await place(a, 8.9); XCTAssertEqual(desk.refusals, 2)
        desk.off(); XCTAssertEqual(desk.refusals, 0); XCTAssertFalse(desk.again); await place(Agenda(), 9); XCTAssertEqual(desk.refusals, 0, "nothing to give")
    }
}
