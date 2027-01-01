import SyncDomain
import TasksDomain
import XCTest
@testable import PhoneCore

/// A Mac that applies every order and publishes, over the transport in memory.
@MainActor private final class Mac {
    let transport = MemorySyncTransport()
    var picture: SyncPicture, number = 0, refuse = false, refuses: (SyncOrder) -> Bool = { _ in false }
    /// A list that does not answer: its orders stay, with why.
    var holds: (SyncOrder) -> String? = { _ in nil }
    /// It publishes only its days, as the real one: of a block beyond them the phone hears nothing, and its tasks are `later`.
    var short = false
    init(_ picture: SyncPicture) { self.picture = picture }
    func work(_ now: Date) async throws {
        var answers: [SyncAnswer] = [], waiting: [String: String] = [:]
        for parcel in transport.parcels.values.sorted(by: { $0.at < $1.at }) {
            let order = try SyncCoding.decode(SyncOrder.self, parcel.parcel.data)
            if let why = holds(order) { waiting[order.id] = why; continue }
            let refuse = refuse || refuses(order)
            if !refuse { picture.apply(order) }
            answers.append(SyncAnswer(order: order.id, device: order.device, outcome: refuse ? .refused("Google no contesta") : .done))
        }
        number += 1
        var picture = picture
        if short {
            let end = picture.days.end, near = Set(picture.blocks.filter { $0.span.start < end }.flatMap(\.tasks).map(\.id)), far = Set(picture.blocks.filter { $0.span.start >= end }.flatMap(\.tasks).map(\.id)).subtracting(near)
            picture.blocks.removeAll { $0.span.start >= end }
            for i in picture.tasks.indices where far.contains(picture.tasks[i].id) { picture.tasks[i].later = true }
        }
        try await transport.publish(SyncCoding.encode(SyncPhoto(log: 1, number: number, takenAt: now, picture: picture, answers: answers, waiting: waiting)))
    }
}

@MainActor final class ConnectionTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian), clock = Date()
    private let today = Day(year: 2026, month: 12, day: 21), folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private func at(_ h: Double) -> Date { today.at(minutes: Int((h * 60).rounded()), calendar) }
    override func setUp() async throws { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!; clock = at(11.7) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func pair() async throws -> (Mac, MemoryAgendaStore, Connection) {
        func span(_ a: Double, _ b: Double) -> SyncSpan { SyncSpan(start: at(a), end: at(b)) }
        let mac = Mac(SyncPicture(days: SyncSpan(start: at(0), end: today.adding(14, calendar).start(calendar)),
            tasks: [SyncTask(id: "luz", title: "Mirar la factura", due: SyncDue(day: "2026-12-18", time: "10:00")), SyncTask(id: "k1", title: "Página de planes")],
            blocks: [SyncBlock(id: "pagos", title: "Conectar pagos", span: span(10, 13), tasks: [SyncBlockTask(id: "k0", title: "Webhook", done: true), SyncBlockTask(id: "k1", title: "Página de planes")]),
                     SyncBlock(id: "comer", title: "Comer", span: span(14, 15), own: false, meet: "https://meet.example.com/x"), SyncBlock(id: "danza", title: "Danza", span: span(15.5, 17))]))
        try await mac.work(clock)
        let store = MemoryAgendaStore(), phone = try Connection(store: store, transport: mac.transport, folder: folder, calendar: calendar) { [unowned self] in clock }
        await phone.sync()
        return (mac, store, phone)
    }
    /// «Mirar la factura» is at 10:00, that is not seen here: to another day, and back, it goes with its hour.
    func testCorrectTimeDoesNotMoveThePlanOrRestartTheTimer() throws {
        var block = SyncBlock(id: "x", title: "Trabajo", span: SyncSpan(start: at(9), end: at(12)))
        let part = SyncStretch(session: "a", index: 0, start: at(9), end: at(9.5))
        block.stretches = [part, SyncStretch(session: "a", index: 1, start: at(10), end: nil)]
        block.measuredStart = at(9)
        block.pauses = [SyncPause(start: at(9.5), end: at(10), name: "Recado")]
        let picture = SyncPicture(days: SyncSpan(start: at(0), end: at(24)), blocks: [block],
                                  work: SyncWork(block: "x", title: "Trabajo", since: at(10), done: 1800, target: 10800))
        let agenda = Connection.agenda(picture, over: Agenda(), now: at(11), calendar)
        var changed = agenda
        let first = try XCTUnwrap(agenda.block("x")?.work?.stretches?.first)
        XCTAssertFalse(changed.correctTime("x", first, start: at(9), end: at(10.5), now: at(11)))
        XCTAssertTrue(changed.correctTime("x", first, start: at(9), end: at(9.75), now: at(11)))
        XCTAssertEqual(changed.block("x")?.work?.pauses.first?.name, "Recado")
        XCTAssertEqual(changed.block("x")?.workedTime(at: at(11)), 6300)
        XCTAssertEqual(changed.block("x")?.end, at(12.25))
        XCTAssertEqual(Connection.ops(from: agenda, to: changed, seen: picture, now: at(11)),
                       [.correctTime(block: "x", from: part, start: at(9), end: at(9.75))])
        AgendaUndo(before: agenda, after: changed).apply(to: &changed, now: at(11))
        XCTAssertEqual(changed, agenda)
    }

    func testNamedPausesKeepTheirOwnHoursAndDoNotRestartTheClock() {
        var block = SyncBlock(id: "x", title: "Trabajo", span: SyncSpan(start: at(9), end: at(12)))
        block.measuredStart = at(9)
        block.pauses = [SyncPause(start: at(9.5), end: at(10), name: "Recado"), SyncPause(start: at(11), end: at(11.25), name: nil)]
        let picture = SyncPicture(days: SyncSpan(start: at(0), end: at(24)), blocks: [block],
                                  work: SyncWork(block: "x", title: "Trabajo", since: at(11.25), done: 5400, target: 10800))
        let agenda = Connection.agenda(picture, over: Agenda(), now: clock, calendar)
        XCTAssertEqual(agenda.block("x")?.work?.pauses.first?.name, "Recado")
        XCTAssertEqual(agenda.block("x")?.workedTime(at: at(11.5)), 6300)
        XCTAssertEqual(agenda.block("x")?.end, at(12.75))
        var changed = agenda
        changed.describePause("x", start: at(11), name: "Llamada", register: false)
        XCTAssertEqual(Connection.ops(from: agenda, to: changed, seen: picture, now: clock),
                       [.describePause(block: "x", start: at(11), from: nil, to: "Llamada", register: false)])
    }

    func testAnotherDayKeepsTheHour() async throws {
        let (mac, store, phone) = try await pair(), before = store.read()
        store.update { $0.setDue("luz", today.adding(1, calendar)) }; let after = store.read(); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "luz" }?.due, SyncDue(day: "2026-12-22", time: "10:00")); XCTAssertTrue(phone.failures.isEmpty)
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0, now: clock) }; await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "luz" }?.due, SyncDue(day: "2026-12-18", time: "10:00"))
        store.update { $0.setDue("luz", nil) }; await phone.sync(); try await mac.work(clock); await phone.sync(); XCTAssertNil(try XCTUnwrap(mac.picture.tasks.first { $0.id == "luz" }).due)
    }
    /// The Mac's picture says nothing of a day so far away: what it refused of it does not stay as if it were there.
    func testABlockRefusedBeyondThePictureGoes() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar).at(minutes: 600, calendar)
        store.update { _ = $0.save(BlockPlan(title: "Revisión anual", start: far, length: 3600), now: clock, calendar) }
        await phone.sync(); let there = store.read().blocks.contains { $0.title == "Revisión anual" }
        mac.refuse = true; try await mac.work(clock); await phone.sync()
        XCTAssertTrue(there); XCTAssertEqual(phone.failures.map(\.again), [true]); XCTAssertFalse(store.read().blocks.contains { $0.title == "Revisión anual" })
        mac.refuse = false; phone.answer(phone.failures[0], retry: true); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertTrue(mac.picture.blocks.contains { $0.title == "Revisión anual" }); XCTAssertTrue(phone.failures.isEmpty)
    }
    /// Refused once, moved there again by hand and taken: the notice of the first time, still to be answered, does not put it back.
    func testAnOldRefusalDoesNotMoveABlockBack() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar).at(minutes: 600, calendar), later = far.addingTimeInterval(7200)
        store.update { _ = $0.save(BlockPlan(title: "Revisión anual", start: far, length: 3600), now: clock, calendar) }
        await phone.sync(); try await mac.work(clock); await phone.sync()
        func start() -> Date? { store.read().blocks.first { $0.title == "Revisión anual" }?.start }
        let id = try XCTUnwrap(store.read().blocks.first { $0.title == "Revisión anual" }).id
        store.update { _ = $0.move(id, to: later, now: clock, calendar) }; await phone.sync(); mac.refuse = true; try await mac.work(clock); await phone.sync()
        XCTAssertEqual(start(), far); XCTAssertEqual(phone.failures.count, 1); mac.refuse = false
        store.update { _ = $0.move(id, to: later, now: clock, calendar) }; await phone.sync(); try await mac.work(clock); for _ in 0..<3 { await phone.sync() }
        XCTAssertEqual(start(), later); XCTAssertEqual(mac.picture.blocks.first { $0.id == id }?.span.start, later)
    }
    /// The date of a task goes with its block: refused, both come back, also where the picture does not reach.
    func testARefusedFarBlockGivesItsTaskTheDateBack() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar), next = today.adding(21, calendar); mac.short = true
        store.update { a in a.setDue("luz", far); _ = a.save(BlockPlan(start: far.at(minutes: 600, calendar), length: 3600, tasks: ["luz"]), now: clock, calendar) }
        await phone.sync(); try await mac.work(clock); await phone.sync()
        let id = try XCTUnwrap(store.read().blocks.first { $0.tasks == ["luz"] }).id; XCTAssertEqual(store.read().task("luz")?.due, far)
        store.update { _ = $0.move(id, to: next.at(minutes: 600, calendar), now: clock, calendar) }; await phone.sync()
        XCTAssertEqual(store.read().task("luz")?.due, next, "while it is on its way it is where he left it")
        mac.refuse = true; try await mac.work(clock); await phone.sync()
        XCTAssertEqual(phone.failures.count, 1); XCTAssertEqual(store.read().block(id)?.start, far.at(minutes: 600, calendar))
        XCTAssertEqual(store.read().task("luz")?.due, far); XCTAssertEqual(store.read().task("luz")?.time, "10:00")
    }
    /// Made and moved before the Mac answered, and refused one after the other: the first refusal waits for the second, and then it goes.
    func testAFarBlockRefusedInTwoGoesDoesNotStay() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar).at(minutes: 600, calendar); mac.short = true; mac.refuse = true
        var id = ""
        store.update { id = $0.save(BlockPlan(title: "Revisión anual", start: far, length: 3600), now: clock, calendar)?.id ?? "" }
        await phone.sync(); try await mac.work(clock)
        store.update { _ = $0.move(id, to: far.addingTimeInterval(7200), now: clock, calendar) }; await phone.sync()
        XCTAssertEqual(phone.failures.count, 1); XCTAssertNotNil(store.read().block(id), "its move is still on its way")
        try await mac.work(clock); await phone.sync()
        XCTAssertEqual(phone.failures.count, 2); XCTAssertNil(store.read().block(id))
    }
    /// Moved and refused, with the way back already gone out, and moved again and taken: that old refusal, seen late, does not put it back.
    func testARefusalThatWaitedDoesNotMoveABlockBack() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar).at(minutes: 600, calendar), later = far.addingTimeInterval(7200); mac.short = true
        var id = ""
        store.update { id = $0.save(BlockPlan(title: "Revisión anual", start: far, length: 3600), now: clock, calendar)?.id ?? "" }
        await phone.sync(); try await mac.work(clock); await phone.sync()
        store.update { _ = $0.move(id, to: later, now: clock, calendar) }; await phone.sync()
        mac.refuse = true; try await mac.work(clock); mac.refuse = false
        store.update { _ = $0.move(id, to: far, now: clock, calendar) }; await phone.sync(); XCTAssertEqual(phone.failures.count, 1)
        store.update { _ = $0.move(id, to: later, now: clock, calendar) }; await phone.sync()
        try await mac.work(clock); for _ in 0..<3 { await phone.sync() }
        XCTAssertEqual(mac.picture.blocks.first { $0.id == id }?.span.start, later); XCTAssertEqual(store.read().block(id)?.start, later)
    }
    /// Taken away here and refused, it is still on the Mac, and here, with its task. Asked for again and taken, it goes for good.
    func testAFarBlockWhoseRemovalIsRefusedComesBack() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar).at(minutes: 600, calendar); mac.short = true
        var id = ""
        store.update { id = $0.save(BlockPlan(title: "Revisión anual", start: far, length: 3600, tasks: ["luz"]), now: clock, calendar)?.id ?? "" }
        await phone.sync(); try await mac.work(clock); await phone.sync(); let before = try XCTUnwrap(store.read().block(id))
        store.update { $0.removeBlock(id) }; await phone.sync(); XCTAssertNil(store.read().block(id))
        mac.refuse = true; try await mac.work(clock); await phone.sync(); mac.refuse = false
        XCTAssertEqual(store.read().block(id), before); XCTAssertEqual(store.read().task("luz")?.done, false)
        await phone.sync(); XCTAssertTrue(mac.transport.parcels.isEmpty, "and it is no change of here")
        phone.answer(try XCTUnwrap(phone.failures.first), retry: true); await phone.sync(); XCTAssertNil(store.read().block(id))
        try await mac.work(clock); for _ in 0..<3 { await phone.sync() }
        XCTAssertFalse(mac.picture.blocks.contains { $0.id == id }); XCTAssertNil(store.read().block(id)); XCTAssertTrue(phone.failures.isEmpty)
    }
    /// A move refused and asked for again: taken, it is there also where the picture does not reach.
    func testAFarMoveAskedForAgainIsSeen() async throws {
        let (mac, store, phone) = try await pair(), far = today.adding(20, calendar).at(minutes: 600, calendar), later = far.addingTimeInterval(7200); mac.short = true
        var id = ""
        store.update { id = $0.save(BlockPlan(title: "Revisión anual", start: far, length: 3600), now: clock, calendar)?.id ?? "" }
        await phone.sync(); try await mac.work(clock); await phone.sync()
        store.update { _ = $0.move(id, to: later, now: clock, calendar) }; await phone.sync()
        mac.refuse = true; try await mac.work(clock); await phone.sync(); mac.refuse = false; XCTAssertEqual(store.read().block(id)?.start, far)
        phone.answer(try XCTUnwrap(phone.failures.first), retry: true); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.blocks.first { $0.id == id }?.span.start, later); XCTAssertEqual(store.read().block(id)?.start, later)
    }
    /// What is written goes out when its line is finished, and its project with it, also when it is said later: one task on each side, never two nor none.
    func testTheProjectOfWhatIsWrittenReachesTheMac() async throws {
        for asleep in [false, true] {
            let (mac, store, phone) = try await pair(); var session = CaptureSession()
            mac.picture.tasks.append(SyncTask(id: "caja", title: "Contar la caja", project: "Tienda")); try await mac.work(clock); await phone.sync()
            func write(_ text: String, finished: Bool) async throws {
                session.text = text; store.update { session.write(to: &$0, finished: finished, with: CaptureParserReader(), now: clock, calendar) }
                await phone.sync(); if !asleep { try await mac.work(clock); await phone.sync() }
            }
            try await write("Comprar etiquetas", finished: false); XCTAssertTrue(mac.transport.parcels.isEmpty, "half written, it stays here"); XCTAssertFalse(mac.picture.tasks.contains { $0.title == "Comprar etiquetas" })
            try await write("Comprar etiquetas", finished: true); try await write("Comprar etiquetas para la tienda", finished: true)
            for _ in 0..<2 { try await mac.work(clock); await phone.sync() }
            XCTAssertEqual(mac.picture.tasks.filter { $0.title.hasPrefix("Comprar etiquetas") }.map(\.project), ["Tienda"], asleep ? "asleep" : "awake")
            XCTAssertEqual(store.read().tasks.filter { $0.title.hasPrefix("Comprar etiquetas") }.map(\.project), ["Tienda"], asleep ? "asleep" : "awake")
            XCTAssertTrue(phone.failures.isEmpty); try? FileManager.default.removeItem(at: folder)
        }
    }
    /// Both ends agree and nothing is left to send.
    private func settle(_ mac: Mac, _ store: MemoryAgendaStore, _ phone: Connection) async throws {
        await phone.sync(); let mine = store.read()
        try await mac.work(clock); await phone.sync()
        XCTAssertEqual(store.read().blocks, mine.blocks); XCTAssertEqual(store.read().pending(at: clock), mine.pending(at: clock))
        await phone.sync(); XCTAssertTrue(mac.transport.parcels.isEmpty)
    }

    func testTheMacsDayArrives() async throws {
        let (_, store, _) = try await pair(), a = store.read()
        XCTAssertEqual(a.blocks.map(\.id), ["pagos", "comer", "danza"]); XCTAssertEqual(a.pending(at: clock).map(\.id), ["luz", "k1"])
        XCTAssertEqual(a.task("k0")?.done, true); XCTAssertEqual(a.block("comer")?.isEvent, true)
        XCTAssertEqual(a.block("comer")?.join?.host(), "meet.example.com")
    }
    /// The Mac off for days: it is said, and no longer once it answers. Not after one night.
    func testItSaysThatTheMacDoesNotAnswer() async throws {
        let (mac, store, phone) = try await pair(), began = clock
        store.update { $0.rename("luz", "Pagar la factura"); $0.setPriority("k1", 1) }; await phone.sync()
        clock = began.addingTimeInterval(10 * 3600); await phone.sync(); XCTAssertNil(phone.trouble)
        clock = began.addingTimeInterval(26 * 3600); await phone.sync()
        XCTAssertEqual(phone.trouble?.hasPrefix("1 cambio no ha llegado al Mac. Última noticia suya: "), true, phone.trouble ?? "-"); XCTAssertEqual(phone.trouble?.hasSuffix("a las 11:42"), true)
        // Opened again, it says nothing until it has asked.
        XCTAssertNil(try Connection(store: store, transport: mac.transport, folder: folder, calendar: calendar) { [unowned self] in clock }.trouble)
        // The Mac has it, and it is Todoist that does not answer: that one is not lost.
        mac.holds = { _ in "Todoist no responde" }; try await mac.work(clock); await phone.sync(); clock = clock.addingTimeInterval(20 * 3600); await phone.sync(); XCTAssertNil(phone.trouble); mac.holds = { _ in nil }
        try await mac.work(clock); await phone.sync(); XCTAssertNil(phone.trouble)
        clock = clock.addingTimeInterval(40 * 3600); await phone.sync(); XCTAssertEqual(phone.trouble?.hasPrefix("Sin noticias del Mac desde "), true, phone.trouble ?? "-")
        try await mac.work(clock); await phone.sync(); XCTAssertNil(phone.trouble)
    }
    /// What waits for a list that does not answer says why, once it is not a matter of seconds, and stops saying it by itself.
    func testItSaysWhySomethingWaits() async throws {
        let (mac, store, phone) = try await pair(); XCTAssertNil(phone.waiting)
        mac.holds = { _ in "Tus listas tardan en contestar" }
        store.update { $0.complete("luz", true) }; await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertNil(phone.waiting, "a moment is not worth saying"); XCTAssertTrue(store.read().task("luz")!.done)
        clock += 20; XCTAssertEqual(phone.waiting, "Tus listas tardan en contestar"); XCTAssertNil(phone.trouble)
        mac.holds = { _ in nil }; try await mac.work(clock); await phone.sync()
        XCTAssertNil(phone.waiting, "done: nothing to press"); XCTAssertTrue(phone.failures.isEmpty)
    }
    /// An empty day would look like a free one.
    func testItSaysWhenTheMacHasNotSentAnythingYet() async throws {
        let mac = Mac(SyncPicture(days: SyncSpan(start: at(0), end: at(24)))), store = MemoryAgendaStore()
        let phone = try Connection(store: store, transport: mac.transport, folder: folder, calendar: calendar) { [unowned self] in clock }
        await phone.sync(); XCTAssertNotNil(phone.trouble)
        store.update { $0.tasks.append(TaskEntry(id: "a", title: "Antes del Mac")) }; await phone.sync()
        try await mac.work(clock); await phone.sync()
        XCTAssertNil(phone.trouble); XCTAssertEqual(store.read().task("a")?.title, "Antes del Mac")
    }
    /// Written here, without reaching the queue; then another order takes its number, and the app is opened again.
    func testWhatDidNotReachTheQueueStillLeaves() async throws {
        let (mac, _, _) = try await pair(), store = MemoryAgendaStore(), disks = ["sent": Disk(), "going": Disk(), "queue": Disk(), "photo": Disk()]
        func open() throws -> Connection { try Connection(store: store, transport: mac.transport, files: { disks[$0]! }, calendar: calendar) { [unowned self] in clock } }
        var phone = try open(); await phone.sync()
        mac.refuse = true; store.update { $0.rename("luz", "Pagar la factura") }; await phone.sync(); try await mac.work(clock); await phone.sync(); mac.refuse = false
        let failure = try XCTUnwrap(phone.failures.first)
        disks["queue"]!.next = { .fails }; store.update { $0.tasks.append(TaskEntry(id: "pan", title: "Comprar pan")) }; await phone.sync()
        disks["queue"]!.next = { .fine }; phone.answer(failure, retry: true)
        phone = try open(); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "pan" }?.title, "Comprar pan"); XCTAssertEqual(store.read().task("pan")?.title, "Comprar pan")
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "luz" }?.title, "Pagar la factura")
    }
    /// Its tasks go to the new day with their hours, also one whose hour is already over there.
    func testATaskKeepsItsHour() {
        let yesterday = today.adding(-1, calendar), day = SyncDue(day: yesterday.description, time: "23:00")
        let old = Agenda(tasks: [TaskEntry(id: "tarde", title: "T", due: yesterday, time: "23:00"), TaskEntry(id: "pronto", title: "P", due: yesterday, time: "09:00")],
                         blocks: [Block(id: "x", title: "X", start: yesterday.at(minutes: 600, calendar), end: yesterday.at(minutes: 660, calendar), tasks: ["tarde", "pronto"])])
        let seen = SyncPicture(days: SyncSpan(start: at(0), end: at(24)), tasks: [SyncTask(id: "tarde", title: "T", due: day), SyncTask(id: "pronto", title: "P", due: SyncDue(day: yesterday.description, time: "09:00"))])
        var new = old; let to = new.later(new.block("x")!, now: clock, calendar)!
        XCTAssertTrue(new.moveLater("x", to: to, now: clock, calendar)); XCTAssertEqual(Day(to, calendar), today)
        XCTAssertEqual(Connection.ops(from: old, to: new, seen: seen, now: clock, calendar).filter { if case .setDue = $0 { true } else { false } }, [.setDue(task: "tarde", from: day, to: SyncDue(day: today.description, time: "23:00")),
            .setDue(task: "pronto", from: SyncDue(day: yesterday.description, time: "09:00"), to: SyncDue(day: today.description, time: "09:00"))])
        // By hand it keeps it too, but not to today at one gone by.
        var alone = old; alone.blocks = []; let start = alone; alone.setDue("tarde", today); alone.setDue("pronto", today)
        XCTAssertEqual(Connection.ops(from: start, to: alone, seen: seen, now: clock, calendar), [.setDue(task: "tarde", from: day, to: SyncDue(day: today.description, time: "23:00")), .setDue(task: "pronto", from: SyncDue(day: yesterday.description, time: "09:00"), to: SyncDue(day: today.description))])
    }
    /// Yesterday's block, with a task due then at 23:00, to today and back. The Mac takes no day already past, whatever its hour, unless it is what an order of here moved.
    func testUndoIsSentAsTheUndoOfThatOrder() async throws {
        let (mac, store, phone) = try await pair(), yesterday = today.adding(-1, calendar), was = SyncDue(day: yesterday.description, time: "23:00")
        mac.picture.days = SyncSpan(start: yesterday.start(calendar), end: today.adding(14, calendar).start(calendar)); mac.picture.tasks[0].due = was
        mac.picture.blocks.append(SyncBlock(id: "ayer", title: "Ayer", span: SyncSpan(start: yesterday.at(minutes: 600, calendar), end: yesterday.at(minutes: 660, calendar)), tasks: [SyncBlockTask(id: "luz", title: "Mirar la factura")]))
        mac.refuses = { order in order.undoes == nil && order.ops.contains { if case let .setDue(_, _, to?) = $0 { to.day < "2026-12-21" } else { false } } }
        try await mac.work(clock); await phone.sync()
        XCTAssertEqual(store.read().task("luz")?.time, "23:00", "the hour comes with the photo")
        let before = store.read(), to = before.later(before.block("ayer")!, now: clock, calendar)!
        store.update { XCTAssertTrue($0.moveLater("ayer", to: to, now: clock, calendar)) }
        let after = store.read(); await phone.sync()
        let first = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }
        try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks[0].due, SyncDue(day: today.description, time: "23:00")); XCTAssertEqual(first.count, 1)
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; await phone.sync()
        let back = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }
        XCTAssertEqual(back.map(\.undoes), first.map(\.id)); XCTAssertEqual(back.first?.ops, first.first?.undoing(at: clock))
        try await mac.work(clock); await phone.sync()
        XCTAssertTrue(phone.failures.isEmpty); XCTAssertEqual(mac.picture.tasks[0].due, was)
        XCTAssertEqual(store.read().block("ayer")?.start, before.block("ayer")?.start); XCTAssertEqual(store.read().task("luz"), before.task("luz"))
        // Asked for by hand, the same hour again is a new change and not the undo of an undo.
        store.update { XCTAssertTrue($0.moveLater("ayer", to: to, now: clock, calendar)) }; await phone.sync()
        XCTAssertEqual(try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data).undoes }, [nil])
    }
    /// Somebody invited since: the block cannot be moved from here, so its task stays with it, and it is said.
    func testUndoLeavesTheTaskWithABlockThatStays() async throws {
        let (mac, store, phone) = try await pair(), yesterday = today.adding(-1, calendar)
        mac.picture.days = SyncSpan(start: yesterday.start(calendar), end: today.adding(14, calendar).start(calendar)); mac.picture.tasks[0].due = SyncDue(day: yesterday.description, time: "23:00")
        mac.picture.blocks.append(SyncBlock(id: "ayer", title: "Ayer", span: SyncSpan(start: yesterday.at(minutes: 600, calendar), end: yesterday.at(minutes: 660, calendar)), tasks: [SyncBlockTask(id: "luz", title: "Mirar la factura")]))
        try await mac.work(clock); await phone.sync()
        let before = store.read(), to = before.later(before.block("ayer")!, now: clock, calendar)!
        store.update { XCTAssertTrue($0.moveLater("ayer", to: to, now: clock, calendar)) }
        let after = store.read(); await phone.sync()
        mac.picture.blocks[mac.picture.blocks.count - 1].own = false; try await mac.work(clock); await phone.sync()
        let there = store.read(); XCTAssertEqual(there.block("ayer")?.isEvent, true); XCTAssertEqual(there.task("luz")?.due, today)
        var says: String?; store.update { says = AgendaUndo(before: before, after: after).apply(to: &$0) }; await phone.sync()
        XCTAssertEqual(says, "Ayer ha cambiado y se queda donde está")
        XCTAssertEqual(store.read(), there); XCTAssertTrue(mac.transport.parcels.isEmpty); XCTAssertTrue(phone.failures.isEmpty)
    }
    /// Just updated, before the first sync: the files of before have no hours, and the photo of before does.
    func testFilesWithoutHoursTakeThemFromThePhoto() async throws {
        let (mac, store, phone) = try await pair(), sent = folder.appendingPathComponent("sent.json")
        func bare(_ agenda: Agenda) -> Agenda { var agenda = agenda; for i in agenda.tasks.indices { agenda.tasks[i].time = nil }; return agenda }
        XCTAssertNil(phone.trouble); store.update { $0 = bare($0) }
        try SyncCoding.encode(bare(SyncCoding.decode(Agenda.self, Data(contentsOf: sent)))).write(to: sent)
        let updated = try Connection(store: store, transport: mac.transport, folder: folder, calendar: calendar) { [unowned self] in clock }
        XCTAssertEqual(store.read().task("luz")?.time, "10:00")
        await updated.sync(); XCTAssertTrue(mac.transport.parcels.isEmpty, "and it is no change of here")
    }
    /// One order, whole or not at all: the block, the one it pushes there and its task's day; and back.
    func testABlockGoesToAnotherDay() async throws {
        let (mac, store, phone) = try await pair(), next = today.adding(1, calendar)
        XCTAssertEqual(phone.lastDay, today.adding(13, calendar))
        store.update { a in
            _ = a.save(BlockPlan(start: at(17), length: 3600, tasks: ["luz"]), now: clock, calendar); a.setDue("luz", today)
            _ = a.save(BlockPlan(title: "Otra", start: next.at(minutes: 17 * 60, calendar), length: 3600), now: clock, calendar)
        }
        try await settle(mac, store, phone)
        let before = store.read(), id = before.blocks.first { $0.tasks == ["luz"] }!.id, other = before.blocks.first { $0.title == "Otra" }!.id
        store.update { $0.move(id, to: next.at(minutes: 17 * 60, calendar), now: clock, calendar) }
        let after = store.read(); await phone.sync()
        let orders = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }
        XCTAssertEqual(orders.count, 1)
        XCTAssertEqual(orders.first?.ops.filter { if case .changeBlock = $0 { true } else { false } }.flatMap(\.touches).sorted(), [id, other].sorted())
        XCTAssertTrue(orders.first?.ops.contains { if case let .setDue(task, _, to) = $0 { task == "luz" && to?.day == next.description } else { false } } == true)
        try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks.first { $0.id == id }?.span.start, next.at(minutes: 17 * 60, calendar)); XCTAssertEqual(mac.picture.blocks.first { $0.id == other }?.span.start, next.at(minutes: 18 * 60, calendar))
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks.first { $0.id == id }?.span.start, at(17)); XCTAssertEqual(mac.picture.tasks.first { $0.id == "luz" }?.due?.day, today.description); XCTAssertTrue(phone.failures.isEmpty)
    }
    func testEditsReachTheMac() async throws {
        let (mac, store, phone) = try await pair()
        store.update { $0.rename("luz", "  Pagar la  factura "); $0.setPriority("luz", 1) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "luz" }?.title, "Pagar la factura"); XCTAssertEqual(mac.picture.tasks.first { $0.id == "luz" }?.priority, 1)
        // A new block with one task of the list and one written there; then edited, and undone.
        var plan = BlockPlan(start: at(17), length: 5400, tasks: ["luz", "n"]); plan.fresh = [TaskEntry(id: "n", title: "Llamar al banco")]
        var made: String?
        store.update { made = $0.save(plan, now: clock, calendar)?.id }; try await settle(mac, store, phone)
        func block() -> SyncBlock? { mac.picture.blocks.first { $0.id == made } }
        XCTAssertEqual(block()?.title, "Bloque de trabajo"); XCTAssertEqual(block()?.tasks.map(\.id), ["luz", "n"]); XCTAssertTrue(mac.picture.tasks.contains { $0.id == "n" })
        let before = store.read()
        store.update { a in var p = a.plan(for: a.block(made!)!); XCTAssertEqual(p.title, ""); p.title = "Papeleo"; p.tasks = ["n"]; p.start = at(18); _ = a.save(p, now: clock, calendar) }
        let after = store.read(); try await settle(mac, store, phone)
        XCTAssertEqual(block()?.title, "Papeleo"); XCTAssertEqual(block()?.tasks.map(\.id), ["n"]); XCTAssertEqual(block()?.span.start, at(18)); XCTAssertEqual(store.read().pending(at: clock).map(\.id), ["luz", "k1", "n"])
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; try await settle(mac, store, phone)
        XCTAssertEqual(block()?.title, "Bloque de trabajo"); XCTAssertEqual(block()?.tasks.map(\.id).sorted(), ["luz", "n"]); XCTAssertTrue(phone.failures.isEmpty)
    }
    func testAWholeMorningAgrees() async throws {
        let (mac, store, phone) = try await pair()
        store.update { $0.start("pagos", now: clock, calendar) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.work?.block, "pagos"); XCTAssertEqual(mac.picture.work?.remaining(at: clock), store.read().block("pagos")!.remaining(at: clock))
        clock = at(12); store.update { $0.pause(now: clock, calendar) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.work?.running, false)
        clock = at(12.5); store.update { $0.resume(now: clock, calendar) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.work!.remaining(at: clock)!, store.read().block("pagos")!.remaining(at: clock), accuracy: 1, "a pause does not add time")
        store.update { let end = $0.block("pagos")!.end; $0.resize("pagos", to: end.addingTimeInterval(900), now: clock, calendar) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.work!.remaining(at: clock)!, store.read().block("pagos")!.remaining(at: clock), accuracy: 1)
        clock = at(13); store.update { $0.finish(now: clock, calendar) }; try await settle(mac, store, phone)
        XCTAssertNil(mac.picture.work); XCTAssertEqual(Double(mac.picture.blocks[0].worked), store.read().block("pagos")!.workedTime(at: clock), accuracy: 1)
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "k1" }?.due?.day, "2026-12-21")
    }
    func testPlaceMoveAndCaptureTravelAndUndo() async throws {
        let (mac, store, phone) = try await pair(), before = store.read()
        store.update { a in
            a.place("luz", in: DateInterval(start: at(13), end: at(14))); a.move("danza", to: at(18), now: clock, calendar)
            a.capture(CaptureParserReader().read("Cumpleaños de Luis el 14 de marzo", now: clock, calendar: calendar, projects: []), now: clock, calendar)
            a.setDue("k1", today); a.tasks.append(TaskEntry(id: "mvp", title: "Correos", project: "Tienda", priority: 1, link: URL(string: "https://example.com/a")))
        }
        let after = store.read()
        try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks.first { $0.id == "danza" }?.span.start, at(18)); XCTAssertEqual(mac.picture.reminders.first?.due.day, "2027-03-14")
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "mvp" }?.project, "Tienda"); XCTAssertEqual(mac.picture.tasks.first { $0.id == "mvp" }?.link, "https://example.com/a")
        XCTAssertEqual(store.read().task("mvp")?.link?.absoluteString, "https://example.com/a")
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks.map(\.id), ["pagos", "comer", "danza"]); XCTAssertEqual(mac.picture.reminders, [])
    }
    /// Removed and brought back once the Mac had it: its steps, also the one already done.
    func testUndoingARemovalBringsItsStepsBack() async throws {
        let (mac, store, phone) = try await pair(), before = store.read()
        store.update { $0.removeBlock("pagos") }; let after = store.read()
        try await settle(mac, store, phone); XCTAssertNil(store.read().task("k0"))
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks.first { $0.id == "pagos" }?.tasks.map(\.id), ["k0", "k1"])
    }
    /// Deleted and brought back: in the block where it was.
    func testUndoingADeletedTaskPutsItInItsBlock() async throws {
        let (mac, store, phone) = try await pair(), before = store.read()
        store.update { $0.removeTask("k1") }; let after = store.read()
        try await settle(mac, store, phone); XCTAssertEqual(mac.picture.blocks[0].tasks.map(\.id), ["k0"])
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks[0].tasks.map(\.id), ["k0", "k1"]); XCTAssertTrue(mac.picture.tasks.contains { $0.id == "k1" })
    }
    /// A task of a day that has gone by, done on the Mac: it stayed for ever in the iPhone's list.
    func testATaskOfYesterdayDoneOnTheMacLeavesTheList() async throws {
        let (mac, store, phone) = try await pair()
        clock = today.adding(1, calendar).at(minutes: 540, calendar)
        mac.picture.days = SyncSpan(start: today.adding(1, calendar).start(calendar), end: today.adding(15, calendar).start(calendar)); mac.picture.blocks = []
        try await mac.work(clock); await phone.sync()
        XCTAssertTrue(store.read().pending(at: clock).contains { $0.id == "k1" })
        mac.picture.tasks.removeAll { $0.id == "k1" }; try await mac.work(clock); await phone.sync()
        XCTAssertFalse(store.read().pending(at: clock).contains { $0.id == "k1" })
    }
    /// Every morning: what was left of yesterday goes to today, and the Mac is asleep.
    func testYesterdaysBlockMovedToTodayStaysWhileTheMacSleeps() async throws {
        let (mac, store, phone) = try await pair(), day = today.adding(1, calendar), nine = day.at(minutes: 540, calendar)
        clock = day.at(minutes: 480, calendar)
        let yesterday = mac.picture.blocks
        mac.picture.days = SyncSpan(start: day.start(calendar), end: today.adding(15, calendar).start(calendar)); mac.picture.blocks = []
        try await mac.work(clock); await phone.sync()
        store.update { $0.move("danza", to: nine, now: clock, calendar) }; await phone.sync(); await phone.sync()
        XCTAssertEqual(store.read().block("danza")?.start, nine)
        mac.picture.blocks = yesterday; try await mac.work(clock); await phone.sync()
        XCTAssertEqual(store.read().block("danza")?.start, nine); XCTAssertEqual(store.read().blocks.filter { $0.id == "danza" }.count, 1)
    }
    /// Started, paused and resumed on the Mac, and ended here.
    func testEndingAMacsSessionDoesNotCountItsPause() async throws {
        let (mac, store, phone) = try await pair()
        clock = at(12); mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: at(11.5), done: 1800, target: 7200)
        try await mac.work(clock); await phone.sync()
        XCTAssertEqual(store.read().block("pagos")!.workedTime(at: clock), 3600, accuracy: 1); XCTAssertEqual(store.read().block("pagos")!.remaining(at: clock), 3600, accuracy: 1)
        clock = at(12.25)
        let before = store.read(); store.update { $0.finish(now: clock, calendar) }
        XCTAssertEqual(Connection.ops(from: before, to: store.read(), seen: mac.picture, now: clock).first, .finishWork(block: "pagos", title: "Conectar pagos", since: at(11.5), at: clock))
        try await settle(mac, store, phone); XCTAssertEqual(mac.picture.blocks[0].worked, 4500)
        // Ended in the pause itself: the Mac already has its hours.
        let paused = Agenda(blocks: [Block(id: "x", title: "X", start: at(10), end: at(13), work: Work(start: at(10), pauses: [Pause(start: at(11))]))])
        var ended = paused; ended.finish(now: at(12), calendar)
        XCTAssertEqual(Connection.ops(from: paused, to: ended, seen: mac.picture, now: at(12)), [.finishWork(block: "x", title: "X", since: nil, at: at(11))])
    }
    /// He goes on at the Mac past the hour of the block: the phone's clock ends nothing there, and takes no minutes away.
    func testAMacsSessionPastItsTimeIsNotEndedFromHere() async throws {
        let (mac, store, phone) = try await pair()
        mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: at(11), done: 0, target: 3600)
        try await mac.work(clock); await phone.sync(); XCTAssertEqual(store.read().block("pagos")?.phase(at: clock), .running)
        for hour in [12.02, 12.5, 13.5, 14.25] {
            clock = at(hour); _ = try store.opened(now: clock, calendar); await phone.sync()
            XCTAssertTrue(mac.transport.parcels.isEmpty, "at \(hour) the phone asks for nothing"); XCTAssertEqual(store.read().block("pagos")?.phase(at: clock), .done)
            // And with a photo made while he goes on.
            try await mac.work(clock); await phone.sync(); _ = try store.opened(now: clock, calendar); await phone.sync(); XCTAssertTrue(mac.transport.parcels.isEmpty)
        }
        XCTAssertEqual(mac.picture.work?.elapsed(at: clock), 3.25 * 3600)
        // What he begins here next does end it. The Mac may be asleep since who knows when: no hours are told, or they would be made up.
        clock = at(15.5); store.update { $0.start("danza", now: clock, calendar) }; await phone.sync()
        let ops = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.sorted { $0.number < $1.number }.flatMap(\.ops)
        XCTAssertEqual(ops.first, .finishWork(block: "pagos", title: "Conectar pagos", since: nil, at: clock)); XCTAssertTrue(ops.contains(.startWork(block: "danza", at: clock)))
        // One begun here still ends by itself, and the Mac hears of it.
        try await mac.work(clock); await phone.sync(); clock = at(17.1); _ = try store.opened(now: clock, calendar); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertNil(mac.picture.work); XCTAssertEqual(mac.picture.blocks.first { $0.id == "danza" }?.worked, 5400)
    }
    /// The usual case: it ended there at its hour. The next block begun here does not end it again.
    func testAMacsSessionThatEndedThereIsNotEndedAgain() async throws {
        let (mac, store, phone) = try await pair()
        mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: at(11), done: 0, target: 3600); mac.picture.blocks[0].span = SyncSpan(start: at(11), end: at(12))
        try await mac.work(clock); await phone.sync()
        clock = at(12.02); mac.picture.work = nil; mac.picture.blocks[0].finished = true; mac.picture.blocks[0].worked = 3600; mac.picture.blocks[0].workedUntil = at(12)
        _ = try store.opened(now: clock, calendar); try await mac.work(clock); await phone.sync(); XCTAssertNotNil(store.read().block("pagos")?.work?.end)
        clock = at(15.5); store.update { $0.start("danza", now: clock, calendar) }; await phone.sync()
        let ops = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.flatMap(\.ops)
        XCTAssertFalse(ops.contains { if case .finishWork = $0 { true } else { false } }); try await mac.work(clock); await phone.sync(); XCTAssertEqual(mac.picture.blocks[0].worked, 3600)
    }
    /// Paused there and gone on with here: this clock ends it, or the Mac would count until it wakes.
    func testAMacsSessionGoneOnWithHereEndsHere() async throws {
        let (mac, store, phone) = try await pair()
        mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: nil, done: 1800, target: 3600); try await mac.work(clock); await phone.sync()
        clock = at(17); store.update { $0.resume(now: clock, calendar) }; await phone.sync(); try await mac.work(clock); await phone.sync()
        clock = at(17.75); _ = try store.opened(now: clock, calendar); await phone.sync()
        let ops = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.flatMap(\.ops)
        XCTAssertEqual(ops, [.finishWork(block: "pagos", title: "Conectar pagos", since: at(17), at: at(17.5))])
    }
    /// The same from the lock screen, with nothing sent until the end: those minutes are told, or they would be lost.
    func testAMacsSessionGoneOnWithHereWithoutNetworkKeepsItsMinutes() async throws {
        let (mac, store, phone) = try await pair()
        mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: nil, done: 1800, target: 3600); try await mac.work(clock); await phone.sync()
        clock = at(17); store.update { $0.resume(now: clock, calendar) }
        clock = at(17.75); _ = try store.opened(now: clock, calendar); await phone.sync()
        func ops() throws -> [SyncOp] { try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.sorted { $0.number < $1.number }.flatMap(\.ops) }
        XCTAssertEqual(try ops().last, .finishWork(block: "pagos", title: "Conectar pagos", since: at(17), at: at(17.5)))
        try await mac.work(clock); await phone.sync()
        // Paused and gone on with here, both, before anything could leave.
        mac.picture.blocks[0].finished = false; mac.picture.blocks[0].worked = 0; mac.picture.blocks[0].workedUntil = nil; mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: at(17.8), done: 0, target: 3600)
        clock = at(17.9); try await mac.work(clock); await phone.sync()
        clock = at(18); store.update { $0.pause(now: clock, calendar) }; clock = at(19); store.update { $0.resume(now: clock, calendar) }; clock = at(19.5); store.update { $0.finish(now: clock, calendar) }; await phone.sync()
        XCTAssertEqual(try ops().last, .finishWork(block: "pagos", title: "Conectar pagos", since: at(19), at: at(19.5)))
    }
    /// Paused and resumed on the lock screen with the app asleep: nothing had been sent between the two.
    func testAPauseNobodySentIsNotCountedAsWork() async throws {
        let (mac, store, phone) = try await pair()
        store.update { $0.start("pagos", now: clock, calendar) }; try await settle(mac, store, phone)
        clock = at(12); store.update { $0.pause(now: clock, calendar) }; clock = at(12.5); store.update { $0.resume(now: clock, calendar) }
        clock = at(12.75); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.work!.elapsed(at: clock), 0.55 * 3600, accuracy: 1)
        store.update { $0.pause(now: clock, calendar) }; clock = at(12.8); store.update { $0.resume(now: clock, calendar) }; clock = at(13); store.update { $0.finish(now: clock, calendar) }
        try await settle(mac, store, phone)
        XCTAssertEqual(Double(mac.picture.blocks[0].worked), 0.75 * 3600, accuracy: 1)
        // Begun and ended before anything left: it is not «Lo hice» at its old hour, but at the one it was done.
        clock = at(17.5); store.update { $0.start("danza", now: clock, calendar) }; clock = at(18); store.update { $0.finish(now: clock, calendar) }
        try await settle(mac, store, phone)
        XCTAssertEqual(mac.picture.blocks.first { $0.id == "danza" }?.span.start, at(17.5)); XCTAssertEqual(mac.picture.blocks.first { $0.id == "danza" }?.worked, 1800)
    }
    /// A meeting right behind makes it end sooner after every pause. The Mac is told why, however it leaves; what he asks for goes by itself.
    func testEndingSoonerSaysWhetherItWasThePauses() async throws {
        func sent(_ change: (inout Agenda) -> Void) async throws -> [[SyncOp]] {
            clock = at(11.7); try? FileManager.default.removeItem(at: folder)
            let (mac, store, phone) = try await pair()
            // «Conectar pagos», until 13:00, with the quarter lent to the timer; at 13:15, a meeting.
            mac.picture.work = SyncWork(block: "pagos", title: "Conectar pagos", since: at(11.7), done: 0, target: Int(1.55 * 3600))
            mac.picture.blocks.append(SyncBlock(id: "cita", title: "Cita", span: SyncSpan(start: at(13.25), end: at(14)), own: false)); try await mac.work(clock); await phone.sync()
            XCTAssertEqual(store.read().block("pagos")?.end, at(13.25))
            store.update(change); await phone.sync(); XCTAssertEqual(store.read().block("pagos")!.remaining(at: clock), clock == at(12.2) ? 48 * 60 : 45 * 60, accuracy: 1, "in a pause the end moves, what is left does not")
            return try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.sorted { $0.number < $1.number }.map(\.ops)
        }
        let planned = SyncSpan(start: at(10), end: at(13)), sooner = SyncOp.changeBlock(id: "pagos", from: planned, to: SyncSpan(start: at(10), end: at(12.75)))
        func pause(_ since: Double, _ to: Double) -> SyncOp { .pauseWork(block: "pagos", title: "Conectar pagos", since: at(since), at: at(to)) }
        func twice(_ a: inout Agenda) { a.pause(now: at(12), calendar); a.resume(now: at(12.1), calendar); a.pause(now: at(12.3), calendar); a.resume(now: at(12.45), calendar) }
        // On the lock screen, with the app asleep: all of it at once.
        var orders = try await sent { twice(&$0); clock = at(12.5) }
        XCTAssertEqual(orders, [[pause(11.7, 12)], [.startWork(block: "pagos", at: at(12.1))], [pause(12.1, 12.3)], [sooner, .startWork(block: "pagos", at: at(12.45))]])
        orders = try await sent { twice(&$0); $0.pause(now: at(12.5), calendar); clock = at(12.6) }
        XCTAssertEqual(orders.count, 5); XCTAssertEqual(orders.last, [pause(12.45, 12.5), sooner])
        // The «+15 min» taken back, and paused before that could leave.
        orders = try await sent { $0.resize("pagos", to: at(13), now: at(12), calendar); $0.pause(now: at(12.2), calendar); clock = at(12.2) }
        XCTAssertEqual(orders, [[sooner], [pause(11.7, 12.2)]])
    }
    /// Ended by mistake, undone six seconds later without network, and the block closed by itself: both stretches count.
    func testUndoingAnEndBeforeItLeavesKeepsWhatCameAfter() async throws {
        let (mac, store, phone) = try await pair()
        store.update { $0.start("pagos", now: clock, calendar) }; try await settle(mac, store, phone)
        clock = at(12); let before = store.read(); store.update { $0.finish(now: clock, calendar) }; let after = store.read(); try await settle(mac, store, phone)
        clock = at(12.1); store.update { AgendaUndo(before: before, after: after).apply(to: &$0, now: clock) }
        XCTAssertEqual(store.read().block("pagos")!.workedTime(at: clock), 0.3 * 3600, accuracy: 1)
        clock = at(14); store.update { $0.settle(now: clock, calendar) }
        await phone.sync()
        let last = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.flatMap(\.ops)
        XCTAssertTrue(last.contains(.finishWork(block: "pagos", title: "Conectar pagos", since: at(12.1), at: at(13.1))))
    }
    /// The page shared from Safari has nothing to do with the date the Mac had also changed.
    func testARefusalTakesNothingElseAlong() async throws {
        let (mac, store, phone) = try await pair()
        mac.refuses = { order in order.ops.contains { if case .setDue = $0 { true } else { false } } }
        store.update { $0.tasks.append(TaskEntry(id: "pan", title: "Comprar pan")); $0.setDue("luz", today); $0.setPriority("k1", 1) }
        await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks.map(\.title), ["Mirar la factura", "Página de planes", "Comprar pan"])
        XCTAssertEqual(phone.failures.map(\.title), ["Mirar la factura · Página de planes"], "it says all it is about")
    }
    /// The photo came while Ángel was changing the same thing: the Mac's value stays, and it is said.
    func testAChangeMadeOverAnOldPhotoDoesNotPassForANewOne() async throws {
        let (mac, store, phone) = try await pair()
        mac.picture.tasks[0].due = SyncDue(day: "2026-12-28"); mac.picture.blocks[2].span = SyncSpan(start: at(20), end: at(21)); try await mac.work(clock)
        var calls = 0
        mac.transport.fault = { [unowned self] in calls += 1; if calls == 1 { store.update { $0.setDue("luz", self.today); $0.move("danza", to: self.at(18), now: self.clock, self.calendar) } }; return .none }
        await phone.sync(); await phone.sync()
        let ops = try mac.transport.parcels.values.map { try SyncCoding.decode(SyncOrder.self, $0.parcel.data) }.flatMap(\.ops)
        XCTAssertTrue(ops.contains(.setDue(task: "luz", from: SyncDue(day: "2026-12-18", time: "10:00"), to: SyncDue(day: "2026-12-21"))), "\(ops)")
        XCTAssertTrue(ops.contains(.changeBlock(id: "danza", from: SyncSpan(start: at(15.5), end: at(17)), to: SyncSpan(start: at(18), end: at(19.5)))), "\(ops)")
    }
    /// The Mac may say that another session has those hours: what was done with them is not taken back for it.
    func testLoHiceGoesByItself() {
        let old = Agenda(tasks: [TaskEntry(id: "t", title: "T")], blocks: [Block(id: "x", title: "X", start: at(8), end: at(9), tasks: ["t"])]); var new = old; new.didIt("x")
        XCTAssertEqual(Connection.ops(from: old, to: new, seen: SyncPicture(days: SyncSpan(start: at(0), end: at(24))), now: at(11)),
                       [.logWork(block: "x", title: "X", span: SyncSpan(start: at(8), end: at(9)))])
        new.complete("t", true)
        let orders = Connection.orders(Connection.ops(from: old, to: new, seen: SyncPicture(days: SyncSpan(start: at(0), end: at(24))), now: at(11)), from: old, to: new)
        XCTAssertEqual(orders.map(\.ops), [[.completeTask(id: "t", done: true)], [.logWork(block: "x", title: "X", span: SyncSpan(start: at(8), end: at(9)))]])
    }
    /// Undone and measured for real before anything left: what counts is what was measured.
    func testWorkingAfterUndoingLoHice() {
        let old = Agenda(blocks: [Block(id: "x", title: "X", start: at(8), end: at(9), work: Work(start: at(8), end: at(9)))])
        let new = Agenda(blocks: [Block(id: "x", title: "X", start: at(11), end: at(12), work: Work(start: at(11)))])
        let ops = Connection.ops(from: old, to: new, seen: SyncPicture(days: SyncSpan(start: at(0), end: at(24))), now: at(11.5))
        XCTAssertEqual(ops.first, .unlogWork(block: "x", title: "X", span: SyncSpan(start: at(8), end: at(9)))); XCTAssertEqual(ops.last, .startWork(block: "x", at: at(11)))
    }
    /// The Mac's picture had just left out a step already done, and the app died there: what is missing is not what Ángel deletes.
    func testWhatIsMissingIsNotDeleted() {
        let old = Agenda(tasks: [TaskEntry(id: "a", title: "A", done: true), TaskEntry(id: "b", title: "B"), TaskEntry(id: "c", title: "C")], blocks: [Block(id: "x", title: "X", start: at(10), end: at(11))], reminders: [Reminder(id: "r", title: "R", day: today)])
        var new = old; new.tasks.removeAll { $0.id != "c" }; new.blocks = []; new.reminders = []
        let empty = SyncPicture(days: SyncSpan(start: at(0), end: at(24)))
        XCTAssertEqual(Connection.ops(from: old, to: new, seen: empty, now: clock), [])
        new = old; new.removeTask("b"); new.removeBlock("x"); new.removeReminder("r")
        XCTAssertEqual(Connection.ops(from: old, to: new, seen: empty, now: clock).count, 3)
        AgendaUndo(before: old, after: new).apply(to: &new); XCTAssertEqual(Connection.ops(from: old, to: new, seen: empty, now: clock), [])
    }
    /// «Deshacer» of an answer lasts: the Mac forgets it too, and it asks again.
    func testAnAnswerTakenBackDoesNotComeBack() async throws {
        let (mac, store, phone) = try await pair(); mac.picture.answers = ["reyes": "nunca"]; try await mac.work(clock); await phone.sync(); let before = store.read(); XCTAssertEqual(before.answers, ["reyes": .never])
        store.update { $0.answers?["cumple-marta"] = .done; $0.tasks.append(TaskEntry(id: "regalo", title: "Comprar el regalo de Marta")) }; let after = store.read(); await phone.sync(); try await mac.work(clock); await phone.sync(); XCTAssertEqual(mac.picture.answers?["cumple-marta"], "ya")
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0, now: self.clock) }; XCTAssertNil(store.read().answers?["cumple-marta"])
        for _ in 0..<2 { await phone.sync(); XCTAssertEqual(store.read().answers, ["reyes": .never], "also while the Mac does not answer"); try await mac.work(clock) }
        await phone.sync(); XCTAssertEqual(store.read().answers, ["reyes": .never]); XCTAssertNil(store.read().task("regalo")); XCTAssertEqual(mac.picture.answers?["cumple-marta"], "")
    }
    /// Its block is of a day the Mac's picture does not reach: how often it comes back is still known here, and «Apuntar» does not make another.
    func testHowOftenIsKeptBeyondThePicture() {
        var task = TaskEntry(id: "basura", title: "Sacar la basura", due: today.adding(20, calendar), repeats: true); task.rule = "FREQ=WEEKLY;BYDAY=MO"
        let far = today.adding(20, calendar).at(minutes: 600, calendar), mine = Agenda(tasks: [task], blocks: [Block(id: "casa", title: "Casa", start: far, end: far.addingTimeInterval(3600), tasks: ["basura"])])
        let there = SyncTask(id: "basura", title: "Sacar la basura", due: SyncDue(day: "\(today.adding(20, calendar))"), later: true, repeats: true), picture = SyncPicture(days: SyncSpan(start: at(0), end: today.adding(14, calendar).start(calendar)), tasks: [there])
        XCTAssertEqual(Connection.agenda(picture, over: mine, now: clock, calendar).task("basura")?.rule, "FREQ=WEEKLY;BYDAY=MO")
    }
    /// What he answers to a contact's birthday stays here; the present he writes down goes, as any task he writes.
    func testAContactNeverReachesTheMac() async throws {
        let (mac, store, phone) = try await pair(); mac.picture.answers = [:]; try await mac.work(clock); await phone.sync(); let people = Person.reminders([Person(id: "A1B2", name: "Marta Ruiz", month: 12, day: 28), Person(id: "C3D4", name: "Luis", month: 12, day: 29)], now: clock, calendar)
        func said() -> String { mac.transport.parcels.values.map { String(decoding: $0.parcel.data, as: UTF8.self) }.joined() }
        var seen = store.read(); seen.people = people; let rows = seen.asking(now: clock, calendar).filter { $0.id.hasPrefix(Person.prefix) }; XCTAssertEqual(rows.count, 2); let before = store.read()
        store.update { $0 = seen; $0.answer(rows[0].offer, .done, now: self.clock, self.calendar) }; await phone.sync(); XCTAssertEqual(said(), "", "nothing leaves"); let after = store.read()
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0, now: self.clock) }; await phone.sync(); XCTAssertEqual(said(), "")
        store.update { $0.answer(rows[1].offer, .write, now: self.clock, self.calendar) }; await phone.sync(); XCTAssertTrue(said().contains("Comprar el regalo de Luis")); store.update { $0.answer(rows[1].offer, .write, now: self.clock, self.calendar) }; XCTAssertEqual(store.read().tasks.count { $0.title.hasSuffix("Luis") }, 1, "pressed twice"); for word in ["Marta", "C3D4", "12-29", "nota", "note", "contacto"] { XCTAssertFalse(said().contains(word), word) }
        let kept = try FileManager.default.subpathsOfDirectory(atPath: folder.path).compactMap { try? String(contentsOf: self.folder.appendingPathComponent($0), encoding: .utf8) }.joined(); XCTAssertFalse(kept.contains("Marta")); XCTAssertFalse(kept.isEmpty)
    }
    /// «Cada lunes sacar la basura»: written here, how often goes with it, and the day it begins. «Deshacer» knows it as its own after going and coming back.
    func testWhatRepeatsSaysHowOften() async throws {
        let (mac, store, phone) = try await pair(), what = CaptureParserReader().read("Cada lunes y jueves sacar la basura", now: clock, calendar: calendar, projects: []); var card: CapturePreview?
        func sent() throws -> [SyncOp] { try mac.transport.parcels.values.flatMap { try SyncCoding.decode(SyncOrder.self, $0.parcel.data).ops } }
        mac.picture.answers = [:]; mac.picture.repeats = true; try await mac.work(clock); await phone.sync(); let before = store.read()
        store.update { card = $0.capture(what, now: self.clock, self.calendar) }; let after = store.read(); await phone.sync()
        XCTAssertEqual(card?.title, "A la lista, cada lunes y jueves"); let made = try XCTUnwrap(store.read().tasks.first { $0.title == "Sacar la basura" }); XCTAssertEqual(made.repeats, true, "also while the Mac does not answer")
        XCTAssertEqual(try sent(), [.createTask(id: made.id, title: "Sacar la basura", due: SyncDue(day: "2026-12-21"), detail: SyncTaskDetail(repeats: "FREQ=WEEKLY;BYDAY=MO,TH"))])
        try await mac.work(clock); await phone.sync(); store.update { AgendaUndo(before: before, after: after).apply(to: &$0, now: self.clock) }; XCTAssertNil(store.read().task(made.id)); await phone.sync(); try await mac.work(clock); XCTAssertFalse(mac.picture.tasks.contains { $0.id == made.id })
        // The Mac of the version before, that keeps his answers and would make it once: he sees it in its name.
        mac.picture.repeats = nil; try await mac.work(clock); await phone.sync(); store.update { $0.capture(what, now: self.clock, self.calendar) }; await phone.sync()
        XCTAssertEqual(try sent().compactMap { if case let .createTask(_, title, _, detail) = $0 { "\(title) \(detail?.repeats ?? "una vez")" } else { nil } }, ["Sacar la basura (cada lunes y jueves) una vez"])
        // Made once, it is one like any other, and «Deshacer» still knows it.
        let once = try XCTUnwrap(store.read().tasks.first { $0.title.hasPrefix("Sacar") }), was = store.read(); var gone = was; gone.tasks.removeAll { $0.id == once.id }
        try await mac.work(clock); await phone.sync(); let now = try XCTUnwrap(store.read().task(once.id)); XCTAssertNil(now.repeats); XCTAssertEqual(now.title, "Sacar la basura (cada lunes y jueves)")
        // Deleted and brought back, its name says it once.
        let named = store.read(); var out = named; out.removeTask(once.id); XCTAssertEqual(Connection.ops(from: out, to: named, seen: mac.picture, now: clock).compactMap { if case let .createTask(_, title, _, _) = $0 { title } else { nil } }, ["Sacar la basura (cada lunes y jueves)"])
        store.update { AgendaUndo(before: gone, after: was).apply(to: &$0, now: self.clock) }; XCTAssertNil(store.read().task(once.id))
    }
    /// An unreadable or missing file is an empty agenda, never the order to delete everything in Todoist and Google.
    func testALostFileDeletesNothingOnTheMac() async throws {
        let (mac, _, _) = try await pair(), url = folder.appendingPathComponent("agenda.json"), file = FileAgendaStore(url: url), own = folder.appendingPathComponent("own")
        let phone = try Connection(store: file, transport: mac.transport, folder: own, calendar: calendar) { [unowned self] in clock }
        _ = try file.update { $0.answers = ["reyes": .never] }; await phone.sync(); let before = mac.picture; XCTAssertEqual(try file.read().blocks.count, 3); XCTAssertNil(phone.trouble)
        for damage in [{ try Data("{".utf8).write(to: url) }, { try FileManager.default.removeItem(at: url) }] {
            try damage()
            _ = try file.update { $0.tasks.append(TaskEntry(id: "pan", title: "Comprar pan")); $0.answers = ["navidad": .yes] }
            await phone.sync(); try await mac.work(clock); await phone.sync()
            XCTAssertEqual(mac.picture.blocks, before.blocks); XCTAssertEqual(Set(mac.picture.tasks.map(\.id)), Set(before.tasks.map(\.id) + ["pan"]))
            XCTAssertEqual(try file.read().blocks.count, 3); XCTAssertNotNil(try file.read().task("pan")); XCTAssertNotNil(phone.trouble)
            XCTAssertEqual(try file.read().answers, ["reyes": .never, "navidad": .yes], "«No, nunca» is for good")
        }
    }
    /// The app may have been woken by the Mac and closed again before he sees it: it is said until he has had it before him for a day.
    func testThatItWasRecoveredIsSaidAfterOpeningAgain() async throws {
        let (mac, _, _) = try await pair(), url = folder.appendingPathComponent("agenda.json"), file = FileAgendaStore(url: url), own = folder.appendingPathComponent("own")
        func open() throws -> Connection { try Connection(store: file, transport: mac.transport, folder: own, calendar: calendar) { [unowned self] in clock } }
        var phone = try open(); await phone.sync(); phone.looked(); XCTAssertNil(phone.trouble)
        try Data("{".utf8).write(to: url); await phone.sync(); let said = try XCTUnwrap(phone.trouble)
        clock = clock.addingTimeInterval(30 * 3600); phone = try open(); XCTAssertEqual(phone.trouble, said)
        try await mac.work(clock); await phone.sync(); XCTAssertEqual(phone.trouble, said, "a new photo does not take it away"); XCTAssertTrue(mac.transport.parcels.isEmpty)
        phone.looked(); await phone.sync(); clock = clock.addingTimeInterval(3600); phone.looked(); await phone.sync(); XCTAssertEqual(phone.trouble, said)
        clock = clock.addingTimeInterval(23.5 * 3600); phone.looked(); await phone.sync(); XCTAssertNil(phone.trouble)
        phone = try open(); XCTAssertNil(phone.trouble); XCTAssertEqual(try file.read().blocks.count, 3); XCTAssertTrue(mac.transport.parcels.isEmpty)
    }
    /// Where a task stands goes and comes, a day says it by itself, and «Deshacer» puts it back whatever the Mac has said since.
    func testPlacingATask() async throws {
        let (mac, store, phone) = try await pair()
        var one = SyncTask(id: "uno", title: "Ordenar el código", priority: 2); one.bucket = "next"; var two = SyncTask(id: "dos", title: "Presupuesto"); two.bucket = "waiting"
        mac.picture.tasks += [one, two]; try await mac.work(clock); await phone.sync()
        func stands(_ id: String) -> TaskBucket? { let agenda = store.read(); return agenda.task(id).map { agenda.bucket($0, at: clock, calendar) } }
        XCTAssertEqual([stands("uno"), stands("dos")], [.next, .waiting])
        let before = store.read(); store.update { $0.place("uno", .doing) }; let after = store.read()
        XCTAssertEqual(Connection.ops(from: before, to: after, seen: mac.picture, now: clock, calendar), [.placeTask(id: "uno", title: "Ordenar el código", from: "next", to: "doing")])
        await phone.sync(); mac.picture.tasks = mac.picture.tasks.map { var task = $0; if task.id == "uno" { task.worked = 50 }; return task }; try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks.first { $0.id == "uno" }?.bucket, "doing"); XCTAssertEqual(store.read().task("uno")?.worked, 50); XCTAssertTrue(phone.failures.isEmpty)
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }; XCTAssertEqual(stands("uno"), .next)
        await phone.sync(); try await mac.work(clock); await phone.sync(); XCTAssertEqual(mac.picture.tasks.first { $0.id == "uno" }?.bucket, "next")
        // A day ahead takes it out of «Esperando», and nothing else has to be said.
        let today = Day(clock, calendar), waiting = store.read(); store.update { $0.setDue("dos", today.adding(2, calendar), today: today) }; XCTAssertEqual(stands("dos"), .dated)
        XCTAssertEqual(Connection.ops(from: waiting, to: store.read(), seen: mac.picture, now: clock, calendar), [.setDue(task: "dos", from: nil, to: SyncDue(day: today.adding(2, calendar).description))])
        // That day has come with the Mac off: it is for now.
        let agenda = store.read(); XCTAssertEqual(agenda.bucket(agenda.task("dos")!, at: clock.addingTimeInterval(2 * 86400), calendar), .next)
        XCTAssertEqual(agenda.board(at: clock, calendar)[.dated]?.map(\.id).contains("dos"), true)
    }
    /// Nobody's: taking one is no new task, and taking that back never deletes it.
    func testTakingOneOfNobodys() async throws {
        let (mac, store, phone) = try await pair()
        XCTAssertNil(store.read().free, "a Mac that shares no board")
        var one = SyncTask(id: "libre", title: "Fotos del catálogo", project: "Tienda", priority: 2, origin: "notion"); one.backlog = true; one.about = "Las de primavera"; one.page = "https://example.com/libre"
        mac.picture.free = [one]; try await mac.work(clock); await phone.sync()
        XCTAssertEqual(store.read().free, [FreeTask(task: TaskEntry(id: "libre", title: "Fotos del catálogo", project: "Tienda", priority: 2, origin: "notion"), backlog: true, about: "Las de primavera", page: URL(string: "https://example.com/libre"))])
        XCTAssertNil(store.read().task("libre")); XCTAssertFalse(store.read().pending(at: clock).contains { $0.id == "libre" })
        let before = store.read(); store.update { $0.take("libre"); $0.setPriority("libre", 1) }; let after = store.read()
        XCTAssertNotNil(after.task("libre")); XCTAssertEqual(after.free, [])
        XCTAssertEqual(Connection.ops(from: before, to: after, seen: mac.picture, now: clock, calendar), [.claimTask(id: "libre", title: "Fotos del catálogo", backlog: true, taken: true), .setPriority(task: "libre", title: "Fotos del catálogo", from: 2, to: 1)])
        await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.tasks.filter { $0.id == "libre" }.map(\.priority), [1]); XCTAssertEqual(mac.picture.free, []); XCTAssertTrue(phone.failures.isEmpty)
        // «Deshacer», after the Mac has said its own of it.
        store.update { AgendaUndo(before: before, after: after).apply(to: &$0) }
        XCTAssertNil(store.read().task("libre")); XCTAssertEqual(store.read().free?.map(\.id), ["libre"]); XCTAssertNotEqual(store.read().removed?.contains("libre"), true)
        XCTAssertEqual(Connection.ops(from: after, to: store.read(), seen: mac.picture, now: clock, calendar), [.claimTask(id: "libre", title: "Fotos del catálogo", backlog: true, taken: false)])
        await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(mac.picture.free?.map(\.id), ["libre"]); XCTAssertFalse(mac.picture.tasks.contains { $0.id == "libre" })
        // Refused: it leaves his list, and it is said.
        mac.refuse = true; store.update { $0.take("libre") }; await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(phone.failures.map(\.title), ["Fotos del catálogo"]); XCTAssertNil(store.read().task("libre")); XCTAssertEqual(store.read().free?.map(\.id), ["libre"])
    }
    func testOfflineAndRestartLoseNothing() async throws {
        let (mac, store, phone) = try await pair()
        mac.transport.fault = { .lost }
        store.update { $0.tasks.append(TaskEntry(id: "pan", title: "Comprar pan")) }; await phone.sync()
        let again = try Connection(store: store, transport: mac.transport, folder: folder, calendar: calendar) { [unowned self] in clock }
        mac.transport.fault = { .none }
        try await settle(mac, store, again)
        XCTAssertEqual(mac.picture.tasks.filter { $0.title == "Comprar pan" }.count, 1)
    }
    func testARefusalKeepsWhatWasWritten() async throws {
        let (mac, store, phone) = try await pair()
        mac.refuse = true; store.update { $0.tasks.append(TaskEntry(id: "pan", title: "Comprar pan")) }
        await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertEqual(phone.failures.map(\.title), ["Comprar pan"])
        mac.refuse = false; phone.answer(phone.failures[0], retry: true); await phone.sync(); try await mac.work(clock); await phone.sync()
        XCTAssertTrue(phone.failures.isEmpty); XCTAssertNotNil(store.read().task("pan"))
    }
}
