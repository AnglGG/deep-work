@testable import SyncDomain
import XCTest
@testable import PhoneCore

/// The agenda file: now and then there is no room to write.
private final class ShakyStore: AgendaStore, @unchecked Sendable {
    let inner: MemoryAgendaStore; var fails: () -> Bool = { false }
    init(_ agenda: Agenda) { inner = MemoryAgendaStore(agenda) }
    func read() throws -> Agenda { inner.read() }
    func update(_ body: (inout Agenda) throws -> Void) throws -> Agenda { if fails() { throw CocoaError(.fileWriteOutOfSpace) }; return try inner.update(body) }
}
/// Things happen while the network answers: the widget, Siri, a finger.
@MainActor private final class Slow: SyncTransport {
    let inner: SyncTransport; var dead = false, meanwhile: () -> Void = {}
    init(_ inner: SyncTransport) { self.inner = inner }
    private func alive() throws { if dead { throw SyncTransportError.offline(after: nil) } }
    var said = Set<String>()
    func send(_ parcels: [SyncParcel]) async throws {
        if traced { for parcel in parcels where said.insert(parcel.id).inserted { print("   →", (try? SyncCoding.decode(SyncOrder.self, parcel.data)).map { "\($0.number) \($0.ops)".replacingOccurrences(of: "SyncDomain.", with: "") } ?? "") } }
        try alive(); try await inner.send(parcels); meanwhile()
    }
    func remove(_ ids: [String]) async throws { try alive(); try await inner.remove(ids); meanwhile() }
    func photo() async throws -> Data? { try alive(); let data = try await inner.photo(); meanwhile(); return data }
    func publish(_ photo: Data) async throws {}
    func orders(since token: Data?) async throws -> SyncOrderBatch { SyncOrderBatch(parcels: [], removed: [], token: Data(), complete: false) }
}

/// The iPhone as it is, app, widget and share sheet on one file, against a Mac that applies its orders: all that can go wrong, and then calm.
@MainActor private final class PhoneStory {
    var fingers: Fingers, clock: Date, calendar = Calendar(identifier: .gregorian), rough = true, log: [String] = []
    let calm: Bool, store: ShakyStore, world = World(), shelf = MemorySyncTransport(), deskDisk = Disk(), files = ["sent": Disk(), "going": Disk(), "queue": Disk(), "photo": Disk()]
    var desk: SyncDesk!, phone: Connection!, line: Slow!
    /// What was written and had not left with the file: only the notice is left.
    var lostFile = false, original = Set<String>()
    /// Texts that the Mac changed or took away.
    var elsewhere = Set<String>()
    /// Orders the phone has said were left half made: refused, and refused again on taking them back.
    var halves = Set<String>()
    /// Hours that went by with a block running on the phone.
    var worked: [String: [DateInterval]] = [:]
    var stats: [String: Int] = [:]

    /// `calm`: nobody touches the Mac and it refuses nothing.
    init(_ seed: Int, calm: Bool) throws {
        fingers = Fingers(seed); clock = Fingers.start(seed); self.calm = calm
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        store = ShakyStore(Agenda()); world.clock = clock
        let sample = Agenda.sample(now: clock, calendar)
        for task in sample.tasks { world.tasks[task.id] = SyncTask(id: task.id, title: task.title, project: task.project, due: task.due.map { SyncDue(day: $0.description, time: task.id == "b" ? "10:00" : nil) }, done: task.done) }
        for block in sample.blocks { world.blocks[block.id] = SyncBlock(id: block.id, title: block.title, project: block.project, span: SyncSpan(start: block.start, end: block.end), own: !block.isEvent, tasks: block.tasks.compactMap(sample.task).map { SyncBlockTask(id: $0.id, title: $0.title, done: $0.done) }) }
        for r in sample.reminders { world.reminders[r.id] = SyncReminder(id: r.id, title: r.title, due: SyncDue(day: r.day.description), yearly: r.yearly) }
        original = Set(sample.tasks.map(\.title) + sample.blocks.filter { !$0.isEvent }.map(\.title) + sample.reminders.map(\.title))
        shelf.fault = { [unowned self] in guard rough, fingers.dice.chance(25) else { return .none }; return [.lost, .answerLost, .partial][fingers.dice.roll(3)] }
        store.fails = { [unowned self] in rough && fingers.dice.chance(3) }
        for disk in files.values { disk.next = { [unowned self] in guard rough else { return .fine }; return fingers.dice.chance(3) ? .writesAndDies : fingers.dice.chance(3) ? .fails : .fine } }
        for disk in files.values { disk.died = { [unowned self] in line?.dead = true; files.values.forEach { $0.dead = true } } }
        if !calm { world.refuses = { [unowned self] _ in guard rough else { return nil }; return fingers.dice.chance(4) ? .refused("Google no lo aceptó") : fingers.dice.chance(4) ? .later("Google no responde") : nil } }
        try restartDesk(); try open()
    }
    func restartDesk() throws { desk = try SyncDesk(transports: ["icloud": shelf], store: deskDisk, host: world, now: { [unowned self] in clock }) }
    /// The app opens (again), over what is on disk.
    func open() throws {
        phone = nil
        while phone == nil {
            files.values.forEach { $0.dead = false }; line = Slow(shelf)
            line.meanwhile = { [unowned self] in if rough, fingers.dice.chance(12) { stats["a la vez", default: 0] += 1; try? touch() } }
            phone = try? Connection(store: store, transport: line, files: { files[$0]! }, calendar: calendar) { [unowned self] in clock }
        }
    }
    func note(_ what: String) { log.append("\(clock.formatted(.iso8601)) \(what)"); if traced { print(log.last!) } }
    func touch() throws {
        var name: String?, copy = fingers
        let before = store.inner.read(), after = try store.update { name = copy.touch(&$0, now: clock, calendar) }
        fingers = copy
        // «Lo hice», undone.
        for block in after.blocks where block.work == nil && before.block(block.id)?.work != nil { worked[block.id] = nil }
        if let name { note(name); if name.hasPrefix("lo hice"), let block = store.inner.read().blocks.first(where: { name == "lo hice " + $0.title && $0.work?.pauses.isEmpty == true }) { worked[block.id, default: []].append(DateInterval(start: block.work!.start, end: block.work!.end!)) } }
    }
    /// Blocks the phone has ever shown: the others may come with a photo of more days.
    var known = Set<String>()
    func pass(_ seconds: TimeInterval) {
        known.formUnion(store.inner.read().blocks.map(\.id))
        let later = clock.addingTimeInterval(seconds)
        if let block = store.inner.read().running(at: clock), block.openPause == nil, min(later, block.end) > clock { worked[block.id, default: []].append(DateInterval(start: clock, end: min(later, block.end))) }
        clock = later; world.clock = clock
    }
    func sync() async throws {
        await phone.sync()
        hear()
        if traced { print("   sincroniza; días \(world.picture().days.start.formatted(.iso8601)); aquí", store.inner.read().blocks.filter { !$0.isEvent }.map { "\($0.id.prefix(6)) \($0.start.formatted(.iso8601)) \($0.phase(at: clock)) \(Int($0.workedTime(at: clock)))" }) }
        if files.values.contains(where: \.dead) { note("la app muere"); stats["muertes", default: 0] += 1; try open() }
        _ = try? store.update { $0.settle(now: clock, calendar) }
    }
    func step() async throws {
        pass(fingers.wait() / 2)
        switch fingers.dice.roll(14) {
        case 0...4: do { try touch() } catch { return }; if fingers.dice.chance(70) { try await sync() }
        case 5: _ = try? store.update { a in a.settle(now: clock, calendar); if a.running(at: clock) != nil { fingers.widget(&a, clock, calendar); note("widget") } }
        case 6: var copy = fingers; if (try? store.update { copy.capture(&$0, clock, calendar) }) != nil { fingers = copy; note("compartir \(fingers.serial)") }
        case 7, 8:
            try await sync()
            // The file is damaged or gone: it begins from nothing.
            if fingers.dice.chance(4) { store.fails = { false }; _ = try store.update { $0 = Agenda(); $0.lost = true }; store.fails = { [unowned self] in rough && fingers.dice.chance(3) }; fingers.undo = nil; note("se pierde el archivo"); stats["archivos perdidos", default: 0] += 1; lostFile = true }
        case 9, 10: await desk.sync(); note("el Mac"); if traced { print("   Mac", world.blocks.values.filter(\.own).map { "\($0.id.prefix(6)) \($0.span.start.formatted(.iso8601)) \($0.finished) \($0.worked)" }.sorted(), world.open as Any) }
        case 11: if fingers.dice.chance(30) { try open(); note("abrir otra vez") } else if fingers.dice.chance(20) { shelf.expireToken = true } else if fingers.dice.chance(20) { try restartDesk() }
        case 12: guard let failure = phone.failures.first else { return }
            if fingers.dice.chance(70) { phone.answer(failure, retry: true); note("insistir \(failure.title)") } else { note("descartar \(failure.title)"); phone.answer(failure, retry: false)
                // Dead right after writing it down, it is opened without the notice: thrown away all the same.
                if files.values.contains(where: \.dead) { try open() }
                if !phone.failures.contains(where: { $0.id == failure.id }) { fingers.binned.formUnion(fingers.written.map(\.text).filter { failure.title.contains($0) }) } }
            if files.values.contains(where: \.dead) { try open() }
        default: guard !calm else { return }; mac()
        }
    }
    /// Ángel, on the Mac.
    func mac() {
        let n = fingers.word("Mac"), task = world.tasks.keys.sorted().randomElement(using: &fingers.dice), block = world.blocks.values.filter(\.own).map(\.id).sorted().randomElement(using: &fingers.dice)
        func make(_ op: SyncOp) { world.make(SyncStep(op: op, id: n, undoes: nil, ended: false)) }
        switch fingers.dice.roll(9) {
        case 0: make(.createTask(id: n, title: n, due: nil))
        case 1: if let task { elsewhere.insert(world.tasks[task]!.title); make(.setTitle(task: task, from: "", to: n)) }
        case 2: if let task { make(.setDue(task: task, from: nil, to: SyncDue(day: fingers.day(Day(clock, calendar), calendar).description))) }
        case 3: if let task { make(.completeTask(id: task, done: !world.tasks[task]!.done)) }
        case 4: if let task { elsewhere.insert(world.tasks[task]!.title); make(.deleteTask(id: task, title: "", due: nil)) }
        case 5, 6: if let block { let start = fingers.hour(Day(clock, calendar), calendar); make(.changeBlock(id: block, from: world.blocks[block]!.span, to: SyncSpan(start: start, end: start.addingTimeInterval(3600)))) }
        case 7: if let block { elsewhere.insert(world.blocks[block]!.title); make(.editBlock(id: block, at: clock, from: SyncBlockText(title: "", tasks: []), to: SyncBlockText(title: n, tasks: []))) }
        default:
            if let open = world.open?.block { make(.finishWork(block: open, title: "", since: world.open?.since, at: clock)) } else if let block { make(.startWork(block: block, at: clock)) }
        }
        note("\(n), en el Mac")
    }
    func hear() { for failure in phone.failures where failure.reason.contains("no se pudo deshacer") { halves.insert(failure.title) } }
    func settle() async throws {
        rough = false
        if files.values.contains(where: \.dead) { try open() }
        for _ in 0..<8 { await phone.sync(); _ = try store.update { $0.settle(now: clock, calendar) }; await desk.sync() }
        await phone.sync(); hear()
    }

    /// The same day to the eye.
    static func seen(_ a: Agenda, _ now: Date, _ days: SyncSpan) -> [String] {
        a.tasks.filter { !$0.done }.map { "tarea \($0.id) \($0.title) \($0.due.map(\.description) ?? "-") \($0.priority ?? 4)" }.sorted()
            + a.blocks.filter { $0.end > days.start && $0.start < days.end }.map { "bloque \($0.id) \($0.title) \($0.work == nil ? "\(Int($0.start.timeIntervalSince1970) / 60)" : "") \($0.phase(at: now)) \($0.tasks.filter { a.task($0) != nil }.sorted())" }.sorted()
            + a.reminders.map { "aviso \($0.id) \($0.title) \($0.day)" }.sorted()
    }
    func verify(_ drawn: Agenda?) throws {
        let mine = store.inner.read(), picture = world.picture(), days = picture.days, tale = log.suffix(40).joined(separator: "\n")
        func fail(_ what: String) -> String { "\(what)\n\(tale)" }
        // Both alike.
        let there = Self.seen(Connection.agenda(picture, over: Agenda(), now: clock, calendar), clock, days), here = Self.seen(mine, clock, days)
        let apart = Set(there).symmetricDifference(here)
        try need(apart.isEmpty, fail("Mac e iPhone no acaban iguales. Solo en el Mac \(Set(there).subtracting(here).sorted()), solo en el iPhone \(Set(here).subtracting(there).sorted())"))
        try need(shelf.parcels.isEmpty, fail("queda algo por llegar"))
        // What the Mac had is still there unless somebody took it away.
        let left = Set(world.tasks.values.map(\.title) + world.blocks.values.map(\.title) + world.reminders.values.map(\.title)), gone = original.subtracting(left).subtracting(fingers.binned).subtracting(elsewhere)
        try need(gone.isEmpty, fail("desaparece del Mac \(gone); avisos: \(phone.failures.map(\.title))"))
        // Nothing written is lost.
        if lostFile { return }
        let texts = Set(world.tasks.values.map(\.title) + world.blocks.values.map(\.title) + world.reminders.values.map(\.title)), told = phone.failures.map(\.title).joined(separator: "\n")
        for (id, text) in fingers.written where !fingers.binned.contains(text) && !elsewhere.contains(text) {
            try need(texts.contains(text) || told.contains(text), fail("«\(text)» (\(id)) no está en ningún sitio; avisos: \(told)"))
        }
        // Nothing twice.
        for (id, times) in world.created { try need(times == 1, fail("\(id) creado \(times) veces")) }
        for (_, text) in fingers.written { try need(world.tasks.values.filter { $0.title == text }.count <= 1 && (world.blocks.values.filter { $0.title == text }.count <= 1 || world.tasks.values.contains { $0.title == text }) && world.reminders.values.filter { $0.title == text }.count <= 1, fail("«\(text)» está dos veces: \(world.tasks.values.filter { $0.title == text }) \(world.blocks.values.filter { $0.title == text })")) }
        for id in world.blocks.keys {
            guard let task = world.tasks["t-" + id] else { continue }
            // Google kept the block and the task could not be taken back either: he has been told so.
            try need(halves.contains { $0.contains(task.title) }, fail("\(id) está en el día y en la lista, y nadie lo ha dicho; avisos: \(phone.failures.map { "\($0.title): \($0.reason)" })"))
            stats["a medias, y dicho", default: 0] += 1
        }
        try need(world.trampled.isEmpty, fail("pisa lo que no había visto: \(world.trampled)"))
        try need(world.dragged.isEmpty, fail("mueve el inicio de un bloque en marcha: \(world.dragged)"))
        for failure in phone.failures { try need(!failure.title.isEmpty, fail("un aviso sin decir de qué: \(failure.reason)")) }
        stats["avisos", default: 0] += phone.failures.count
        guard calm else { return }
        try need(phone.failures.isEmpty, fail("solo, nada se rechaza: \(phone.failures)"))
        for (id, parts) in worked where world.blocks[id] != nil {
            var sum = 0.0, until = Date.distantPast
            for part in parts.sorted(by: { $0.start < $1.start }) where part.end > until { sum += part.end.timeIntervalSince(max(until, part.start)); until = part.end }
            let open = world.open.map { $0.block == id && $0.since != nil ? clock.timeIntervalSince($0.since!) : 0 } ?? 0
            try need(abs(Double(world.blocks[id]!.worked) + open - sum) < 60, fail("\(id): \(sum) s trabajados y el Mac cuenta \(Double(world.blocks[id]!.worked) + open)"))
        }
        if let drawn, drawn.lost != true {
            known.formUnion(drawn.blocks.map(\.id))
            let was = Self.seen(drawn, clock, days), here = here.filter { line in !line.hasPrefix("bloque ") || known.contains(String(line.split(separator: " ")[1])) }
            try need(was == here, fail("no acaba como lo dejó (\(Day(clock, calendar))). Falta \(Set(was).subtracting(here).sorted()), sobra \(Set(here).subtracting(was).sorted())"))
        }
    }
}

@MainActor final class ConnectionStoryTests: XCTestCase {
    private func tell(calm: Bool, _ few: Int) async {
        var failures = 0, stats: [String: Int] = [:]
        for seed in seeds(few) {
            do {
                let story = try PhoneStory(seed, calm: calm)
                await story.desk.sync(); await story.phone.sync()
                for _ in 0..<50 { try await story.step() }
                let drawn = calm ? story.store.inner.read() : nil
                try await story.settle(); try story.verify(drawn)
                stats.merge(story.stats, uniquingKeysWith: +)
            } catch { failures += 1; XCTFail("semilla \(seed): \((error as NSError).domain)"); if failures > 3 { return } }
        }
        print("historias", calm ? "solo" : "con el Mac", stats)
    }
    /// Pausing and going on moves what comes behind, and it stays there: the Mac does not take it for beginning on both. At random it almost never comes up.
    func testGoingOnMovesWhatComesBehind() async throws {
        let story = try PhoneStory(0, calm: true), calendar = story.calendar, today = Day(story.clock, story.calendar)
        func at(_ hour: Double) -> Date { today.at(minutes: Int(hour * 60), calendar) }
        func both() async throws { try await story.sync(); await story.desk.sync(); try await story.sync() }
        func stand(_ hour: Double) { story.pass(at(hour).timeIntervalSince(story.clock)) }
        func hour(_ id: String) -> [Date?] { [story.store.inner.read().block(id)?.start, story.world.blocks[id]?.span.start] }
        story.rough = false; stand(9.5)
        story.world.blocks = Dictionary(uniqueKeysWithValues: [("x", 10.0, 11.0), ("y", 11, 12)].map { ($0.0, SyncBlock(id: $0.0, title: $0.0, span: SyncSpan(start: at($0.1), end: at($0.2)))) })
        await story.desk.sync(); try await both()
        stand(10); try story.store.update { $0.start("x", now: story.clock, calendar) }; try await both()
        stand(10.5); try story.store.update { $0.pause(now: story.clock, calendar) }; try await both()
        stand(10.75); try story.store.update { $0.resume(now: story.clock, calendar) }; try await both()
        XCTAssertEqual(hour("y"), [at(11.25), at(11.25)]); XCTAssertEqual(story.world.open?.running, true)
        // Again with a meeting behind instead: it ends there, sooner.
        stand(10.8); try story.store.update { $0.pause(now: story.clock, calendar) }; try await both()
        story.world.blocks["y"]?.own = false; story.world.blocks["y"]?.movable = false; await story.desk.sync(); try await both()
        stand(10.9); try story.store.update { $0.resume(now: story.clock, calendar) }; try await both()
        XCTAssertEqual(story.store.inner.read().block("x")?.end, at(11.25)); XCTAssertEqual(story.world.open?.running, true); XCTAssertTrue(story.phone.failures.isEmpty)
    }
    func testStoriesOfThePhoneAlone() async { await tell(calm: true, 45) }
    func testStoriesWithTheMacChangingThings() async { await tell(calm: false, 45) }
}
