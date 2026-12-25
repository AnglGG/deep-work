import AppKit
@testable import DesktopComposition
@testable import AppShell
import CalendarAdapter
import CalendarDomain
import CaptureDomain
import NativeApp
@testable import PlannerUI
import RoutinesDomain
import Sessions
@testable import SyncDomain
import TasksDomain

/// SplitMix64: the same seed is the same story.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed); state = next() ^ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func roll(_ n: Int) -> Int { Int.random(in: 0..<n, using: &self) }
    mutating func chance(_ percent: Int) -> Bool { roll(100) < percent }
}
private func need(_ ok: Bool, _ what: @autoclosure () -> String) throws { if !ok { throw NSError(domain: what(), code: 1) } }

private final class Keys: GoogleCredentialStore {
    var value: GoogleCredentials? = GoogleCredentials(client: GoogleClient(clientID: "id", clientSecret: "secret"), refreshToken: "refresh", account: "yo@example.com")
    func read() -> GoogleAccess { value.map { .granted($0) } ?? .absent }
    func save(_ new: GoogleCredentials) throws { value = new }
    func remove() { value = nil }
}
/// Google Calendar's API over a dictionary: versions, ids that are never free again, and answers that get lost.
private final class GoogleDouble: GoogleTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String: [String: Any]] = [:], version = 0
    /// For each write, in order: nil, it goes well.
    var fate: () -> (applied: Bool, status: Int)? = { nil }
    var events: [String: [String: Any]] { lock.withLock { kept } }
    /// `blind`: nothing can be read, though what is written gets there. `slow`: what is read arrives just after something is made, and is then of
    /// before; with nothing made, after this long.
    var blind = false, slow = 0.0
    private var posts = 0
    /// Every event it was told to delete, by the id its client gave it.
    private var gone: [String] = []
    var removed: [String] { lock.withLock { gone } }
    var live: [[String: Any]] { events.values.filter { $0["status"] as? String != "cancelled" } }
    func seed(_ id: String, _ title: String, _ start: Date, _ end: Date, own: Bool = true) {
        lock.withLock { version += 1; kept[id] = ["id": id, "etag": "\"\(version)\"", "status": "confirmed", "iCalUID": id + "@google.com", "summary": title, "organizer": ["self": own], "start": ["dateTime": CalendarDates.text(start)], "end": ["dateTime": CalendarDates.text(end)]] }
    }
    func edit(_ id: String, _ change: (inout [String: Any]) -> Void) { lock.withLock { version += 1; if var event = kept[id] { change(&event); event["etag"] = "\"\(version)\""; kept[id] = event } } }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        let before = lock.withLock { posts }, answer = answer(request)
        guard slow > 0, request.httpMethod ?? "GET" == "GET", request.url!.path.hasSuffix("/events") else { return answer }
        let limit = Date().addingTimeInterval(slow)
        while lock.withLock({ posts }) == before, Date() < limit { Thread.sleep(forTimeInterval: 0.0003) }
        // Its answer first: until then what is made is still on its way, and nothing takes it off the screen.
        Thread.sleep(forTimeInterval: 0.002)
        return answer
    }
    private func answer(_ request: URLRequest) -> GoogleResponse {
        lock.withLock {
            func reply(_ status: Int, _ body: Any) -> GoogleResponse { GoogleResponse(status: status, body: try! JSONSerialization.data(withJSONObject: body)) }
            let url = request.url!, path = url.path, method = request.httpMethod ?? "GET"
            if url.host == "oauth2.googleapis.com" { return reply(200, ["access_token": "t", "expires_in": 3600]) }
            if path.hasSuffix("/calendarList") { return reply(200, ["items": [["id": "work", "summary": "Trabajo", "accessRole": "owner", "primary": true]]]) }
            let id = path.components(separatedBy: "/events").last!.replacingOccurrences(of: "/", with: "")
            if method == "GET", id.isEmpty, blind { return reply(503, [:]) }
            // It tells only what changed since the last time, as Google does.
            if method == "GET", id.isEmpty {
                let since = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "syncToken" }?.value.flatMap(Int.init)
                let items = kept.values.filter { event -> Bool in
                    guard let since else { return event["status"] as? String != "cancelled" }
                    return Int((event["etag"] as? String ?? "").filter(\.isNumber)) ?? 0 > since
                }
                return reply(200, ["items": items, "nextSyncToken": "\(version)"])
            }
            if method == "GET" { return kept[id].map { reply(200, $0) } ?? reply(404, [:]) }
            func apply() -> GoogleResponse {
                let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                if method == "POST" {
                    let id = body["id"] as! String
                    guard kept[id] == nil else { return reply(409, [:]) }; posts += 1
                    version += 1; var event = body; event["status"] = "confirmed"; event["iCalUID"] = id + "@google.com"; event["organizer"] = ["self": true]; event["etag"] = "\"\(version)\""; kept[id] = event
                    return reply(200, event)
                }
                guard var event = kept[id], event["status"] as? String != "cancelled" else { return reply(410, [:]) }
                if let match = request.value(forHTTPHeaderField: "If-Match"), match != event["etag"] as? String { return reply(412, [:]) }
                version += 1; event["etag"] = "\"\(version)\""
                if method == "DELETE" { gone.append((((event["extendedProperties"] as? [String: Any])?["private"] as? [String: Any])?["deepworkURL"] as? String).flatMap { $0.split(separator: "/").last.map(String.init) } ?? id); event["status"] = "cancelled"; kept[id] = event; return GoogleResponse(status: 204, body: Data()) }
                for (key, value) in body {
                    if value is NSNull { event[key] = nil } else if key == "extendedProperties", let new = (value as? [String: Any])?["private"] as? [String: Any], new.values.contains(where: { $0 is NSNull }) { event[key] = nil } else { event[key] = value }
                }
                kept[id] = event; return reply(200, event)
            }
            guard let fate = fate() else { return apply() }
            if fate.applied { _ = apply() }
            return GoogleResponse(status: fate.status, body: Data("{}".utf8), retryAfter: 0.001)
        }
    }
}
/// One life of the app on the network: once it dies nothing it asked for gets an answer.
private final class Line: GoogleTransport, @unchecked Sendable {
    let google: GoogleDouble; private let end = NSCondition(); private var dead = false
    init(_ google: GoogleDouble) { self.google = google }
    func cut() { end.lock(); dead = true; end.unlock() }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        end.lock(); while dead { end.wait() }; end.unlock()
        return try google.send(request)
    }
}
/// Todoist: a command id asked twice is one, and the answers get lost too.
private final class TodoistDouble: TaskSource, @unchecked Sendable {
    let cursorKey = "todoist", idempotentCreates = true; private let lock = NSLock()
    private var kept: [String: TaskItem] = [:], answered: [String: String] = [:], count = 0
    var fate: () -> (applied: Bool, error: TaskSourceError)? = { nil }
    var items: [String: TaskItem] { lock.withLock { kept } }
    func edit(_ id: String, _ change: (inout TaskItem?) -> Void) { lock.withLock { var item = kept[id]; change(&item); count += 1; item?.version = "v\(count)"; kept[id] = item } }
    func handles(_ origin: TaskOrigin) -> Bool { origin == .todoist }
    /// Nothing gets there, not even to read.
    var deaf: () -> Bool = { false }
    /// It takes what is sent and does not answer until this is over.
    @MainActor final class Ear { var shut = false }
    @MainActor var ear = Ear()
    /// Neither what is read.
    @MainActor var blank = false
    @MainActor var mute: Bool { get { ear.shut } set { ear.shut = newValue } }
    private func hear() async { let ear = await ear; while await ear.shut { try? await Task.sleep(nanoseconds: 3_000_000) } }
    func pull(cursor: String?) async throws -> TaskPull { while await blank { try? await Task.sleep(nanoseconds: 3_000_000) }; if deaf() { throw TaskSourceError.network("sin red") }; return TaskPull(items: items.values.sorted { $0.originID < $1.originID }, cursor: "c", replacesAll: true) }
    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { if deaf() { throw TaskSourceError.network("sin red") }; return items[originID] }
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }
    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws { try lock.withLock { let fate = fate(); if let fate, !fate.applied { throw fate.error }; kept[originID] = nil; if let fate { throw fate.error } } }
    func apply(_ write: TaskSourceWrite) async throws -> String? { await hear(); return try lock.withLock { let fate = fate(); if let fate, !fate.applied { throw fate.error }; let id = try make(write); if let fate { throw fate.error }; return id } }
    private func make(_ write: TaskSourceWrite) throws -> String? {
        if let id = answered[write.operationID] { return id }
        count += 1
        if case let .create(title, due, _, _, _, link, _) = write.change { let id = "r\(count)"; kept[id] = TaskItem(origin: .todoist, originID: id, title: title, due: due, version: "v\(count)"); kept[id]!.notes = link; answered[write.operationID] = id; return id }
        if case let .restore(copy) = write.change { let id = "r\(count)"; var item = copy; item.id = ""; item.originID = id; item.version = "v\(count)"; kept[id] = item; answered[write.operationID] = id; return id }
        guard let id = write.originID, var item = kept[id] else { throw TaskSourceError.rejected(status: 404, message: "not found") }
        switch write.change {
        case .complete: item.completed = true
        case .uncomplete: item.completed = false
        case let .setDue(due): item.due = due
        case let .setTitle(title): item.title = title
        case let .setPriority(value): item.priority = value
        case .delete: kept[id] = nil; answered[write.operationID] = id; return nil
        default: break
        }
        item.version = "v\(count)"; kept[id] = item; answered[write.operationID] = id
        return nil
    }
}
/// Another list, that stops answering: a Notion board with one task.
private final class BoardDouble: TaskSource, @unchecked Sendable {
    static let origin = TaskOrigin.notion(workspace: "w", database: "d")
    let cursorKey = "notion/w", idempotentCreates = true; private let lock = NSLock()
    private var kept = TaskItem(origin: BoardDouble.origin, originID: "n1", title: "Del tablero", version: "v1")
    @MainActor var mute = false, blank = false
    var item: TaskItem { lock.withLock { kept } }
    func handles(_ origin: TaskOrigin) -> Bool { origin == Self.origin }
    func pull(cursor: String?) async throws -> TaskPull { while await blank { try? await Task.sleep(nanoseconds: 3_000_000) }; return TaskPull(items: [item], cursor: "c", replacesAll: true) }
    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { item }
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }
    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {}
    func apply(_ write: TaskSourceWrite) async throws -> String? {
        while await mute { try? await Task.sleep(nanoseconds: 3_000_000) }
        return lock.withLock { if case let .setTitle(title) = write.change { kept.title = title; kept.version += "+" }; return kept.originID }
    }
}
private final class Paper: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

/// The Mac as it is, over its files, with Google and Todoist in memory, and the iPhone's orders arriving.
@MainActor private final class MacStory {
    let clock = Clock(), keys = Keys(), google = GoogleDouble(), todoist = TodoistDouble(), shelf = MemorySyncTransport(), calm: Bool, undoing: Bool
    private(set) var root: URL
    /// Beside Todoist.
    var others: [TaskSource] = []
    var dice: Dice, runtime: NativeRuntime!, app: DesktopApplication!, phone: SyncClient!, log: [String] = [], rough = true, serial = 0, stats: [String: Int] = [:]
    /// What the phone wrote, and what somebody took away or renamed on purpose.
    var line: Line!, lastBlock = "", written: [String] = [], binned = Set<String>()
    /// The stretch under way on the iPhone, that closes by itself after `left`.
    var worked: [DateInterval] = [], running: (from: Date, left: TimeInterval)?, logged: [String: SyncSpan] = [:]
    var organizer: DesktopOrganizer { app.organizer! }
    var now: Date { Date(timeIntervalSince1970: clock.now / 1000) }

    /// Minds only the undoing ones, and has its own dice: the other stories stay the ones their seeds always told.
    var fickle: Dice, away = false, deaf = false
    /// What the iPhone asked for, one gesture after another: what Todoist must end up with.
    var wished = SyncPicture(days: SyncSpan(start: .distantPast, end: .distantPast)), undoable: (order: SyncOrder, before: SyncPicture)?

    /// `calm`: the network fails, but nobody refuses anything nor touches the Mac. `undoing`: calm, Todoist goes for a while, and what was
    /// just done is taken back, often before it ever left.
    init(_ seed: Int, _ root: URL, calm: Bool, undoing: Bool = false) throws {
        // Its own: one that is over may still be writing down what it had, and the next would open with it.
        self.root = root.appendingPathComponent("story-\(UUID().uuidString)")
        dice = Dice(seed); fickle = Dice(seed &+ 555_555); self.calm = calm; self.undoing = undoing
        let starts = ["2026-12-21T09:00:00+01:00", "2026-12-21T21:40:00+01:00", "2027-03-28T00:20:00+01:00", "2027-10-31T00:50:00+02:00"]
        clock.now = CalendarDates.parse(starts[seed % 4])!.timeIntervalSince1970 * 1000
        let day = Calendar.current.startOfDay(for: now)
        for n in 0..<4 { google.seed("block\(n)", "Bloque \(n)", day.addingTimeInterval(Double(10 + n * 3) * 3600), day.addingTimeInterval(Double(12 + n * 3) * 3600)) }
        google.seed("daily", "Daily", day.addingTimeInterval(9.5 * 3600), day.addingTimeInterval(10 * 3600), own: false)
        for n in 0..<5 { todoist.edit("t\(n)") { $0 = TaskItem(origin: .todoist, originID: "t\(n)", title: "Tarea \(n)", due: n % 2 == 0 ? TaskDue(date: RoutineDays.key(day, .current)) : nil, version: "v") } }
        // Decided before each write, off the main thread but one at a time.
        let fates = NSLock(); var luck = Dice(seed &+ 77_777)
        google.fate = { [weak self] in guard let self else { return nil }; return fates.withLock { guard self.rough else { return nil }; if !calm, luck.chance(5) { return (false, 400) }; return luck.chance(18) ? (luck.chance(50), 503) : nil } }
        todoist.fate = { [weak self] in guard let self else { return nil }; return fates.withLock { guard self.rough else { return nil }; if self.away { return (false, .network("sin red")) }; if !calm, luck.chance(5) { return (false, .rejected(status: 403, message: "no")) }; return luck.chance(18) ? (luck.chance(50), .network("sin red")) : nil } }
        todoist.deaf = { [weak self] in guard let self else { return false }; return fates.withLock { self.rough && self.away && self.deaf } }
        // The desk of a story that is over may still be publishing.
        shelf.fault = { [weak self] in guard let self, rough, dice.chance(20) else { return .none }; return [.lost, .answerLost, .partial][dice.roll(3)] }
        phone = try SyncClient(transport: shelf, queue: Paper(), photo: Paper(), now: { [unowned self] in now })
        try open()
        wished.tasks = organizer.sync!.picture().tasks
    }
    /// The app opens over what is on disk.
    /// `atOnce`: iCloud with the window, as the app itself; otherwise once all is read, as the seeds were told.
    /// `blank`: Todoist does not even answer to the first reading.
    func open(signedIn: Bool = true, atOnce: Bool = false, blank: Bool = false) throws {
        line = Line(google)
        let service = makeGoogleCalendarService(store: keys, transport: line, local: { nil }, pollInterval: nil, background: true, cacheDirectory: root.appendingPathComponent("Calendar"))
        runtime = try NativeRuntime(directory: root, clock: clock, service: service)
        try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
        var services = OrganizerServices(directory: root.appendingPathComponent("Organizer"), sources: [todoist] + others, origins: [OrganizerOrigin(name: "Todoist", cursorKey: "todoist")], refreshInterval: 3600)
        services.createIn = OrganizerDestination(origin: .todoist, label: "Todoist")
        let pulse = Pulse(); app = try DesktopApplication(runtime: runtime, clock: clock, factories: ShellAdapterFactories(pulse: { pulse }), organizer: services)
        organizer.tasks.replace(TaskSyncEngine(store: organizer.tasks.store, sources: [todoist] + others, now: organizer.now, calendar: organizer.calendar, sleep: { _ in }))
        try app.start(); if atOnce { try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 3 }
        if !blank { try wait("arrancar") { organizer.tasks.refreshedAt != nil && !organizer.refreshing } }
        _ = organizer.read(range); if signedIn { try wait("Google") { runtime.calendar.events(in: CalendarRange(start: range.start, end: range.end)).status == "ready" } }
        if !atOnce { try organizer.startSync(["icloud": shelf]); organizer.sync!.patience = 3 }
    }
    var range: DateInterval { let start = Calendar.current.startOfDay(for: now); return DateInterval(start: start.addingTimeInterval(-86400), duration: 15 * 86400) }
    func wait(_ what: String, _ done: () -> Bool) throws { try need(spin(timeout: 10, until: done), "se queda esperando: \(what)\n\(log.suffix(10).joined(separator: "\n"))") }
    func run(_ what: String, _ work: @escaping @MainActor () async -> Void) throws { var over = false; Task { await work(); over = true }; try wait(what) { over } }
    /// What the iPhone asks for, and which blocks: the ones there are, and the ones to take away.
    var planned: Set<String> = ["block0", "block1", "block2", "block3"], unplanned = Set<String>()
    @discardableResult func ask(_ ops: [SyncOp]) throws -> SyncOrder {
        for op in ops { if case let .createBlock(id, _, _, _) = op { planned.insert(id) } else if case let .removeBlock(id, _, _, _) = op { unplanned.insert(id) } }
        return try phone.perform(ops)
    }
    /// Nothing of his leaves Google unless he asks: with nobody refusing anything, every block deleted there is one he took away.
    func kept() throws {
        guard calm else { return }
        let taken = google.removed.filter { planned.contains($0) && !unplanned.contains($0) }
        try need(taken.isEmpty, "nadie ha pedido borrar de Google \(taken)\n\(log.suffix(12).joined(separator: "\n"))")
    }
    /// What is on disk at this very moment, as the app would find it if it died now.
    func moment() throws -> URL {
        let copy = root.deletingLastPathComponent().appendingPathComponent("momento-\(UUID().uuidString)"); try FileManager.default.copyItem(at: root, to: copy); return copy
    }
    /// It died at that moment: what it had asked for never got its answer, and it opens again over what there was.
    func revive(_ moment: URL) throws { close(); todoist.ear = .init(); root = moment; try open() }
    func note(_ what: String) { log.append("\(now.formatted(.iso8601)) \(what)") }
    func close() { organizer.stopSync(); organizer.stop() }

    func word(_ kind: String) -> String { serial += 1; let text = "\(kind) \(serial)"; written.append(text); return text }
    func hours() -> SyncSpan { let start = Calendar.current.startOfDay(for: now).addingTimeInterval(Double(32 + dice.roll(100)) * 900); return SyncSpan(start: start, end: start.addingTimeInterval(Double(2 + dice.roll(7)) * 900)) }
    func gesture() -> [SyncOp] {
        let picture = phone.picture, task = picture.tasks.filter { !$0.done }.randomElement(using: &dice), free = picture.blocks.filter { $0.movable && !$0.finished && $0.worked == 0 && picture.work?.block != $0.id }.randomElement(using: &dice)
        let id = "n\(serial)-\(dice.roll(1_000_000))", today = RoutineDays.key(now, .current)
        switch dice.roll(16) {
        case 0, 1: return [.createTask(id: id, title: word("Apunte"), due: dice.chance(50) ? SyncDue(day: today) : nil, detail: dice.chance(30) ? SyncTaskDetail(priority: 1 + dice.roll(3), link: "https://example.com/\(serial)") : nil)]
        case 2: guard let task else { return [] }; return [.completeTask(id: task.id, done: true)]
        case 3: return picture.doneToday.randomElement(using: &dice).map { [.completeTask(id: $0.id, done: false)] } ?? []
        case 4: guard let task else { return [] }; return [.setDue(task: task.id, from: task.due, to: SyncDue(day: OrganizerFixture.day(now, dice.roll(5))))]
        case 5: guard let task else { return [] }; binned.insert(task.title); return [.setTitle(task: task.id, from: task.title, to: word("Nombre"))]
        case 6: guard let task else { return [] }; return [.setPriority(task: task.id, title: task.title, from: task.priority, to: 1 + dice.roll(4))]
        case 7: guard let task else { return [] }; binned.insert(task.title); return [.deleteTask(id: task.id, title: task.title, due: task.due)]
        case 8, 9: let title = word("Cita"); return [.createTask(id: id, title: title, due: nil), .createBlock(id: id + "b", title: title, span: hours(), tasks: [SyncBlockTask(id: id, title: title)])]
        case 10: guard let free else { return [] }; return [.changeBlock(id: free.id, from: free.span, to: hours())]
        case 11: guard let free else { return [] }; binned.insert(free.title); return [.removeBlock(id: free.id, title: free.title, span: free.span, tasks: free.tasks)]
        case 12:
            guard let free else { return [] }
            var text = SyncBlockText(title: free.title, tasks: free.tasks); binned.insert(free.title); text.title = word("Bloque nuevo")
            if let task, !text.tasks.contains(where: { $0.id == task.id }) { text.tasks.append(SyncBlockTask(id: task.id, title: task.title)) }
            return [.editBlock(id: free.id, at: free.span.start, from: SyncBlockText(title: free.title, tasks: free.tasks), to: text)]
        case 13:
            if let id = logged.keys.sorted().first, let block = picture.blocks.first(where: { $0.id == id && $0.finished }), dice.chance(60) { let span = logged.removeValue(forKey: id)!; worked.removeAll { $0.start == span.start && $0.end == span.end }; return [.unlogWork(block: id, title: block.title, span: span)] }
            guard let block = picture.blocks.first(where: { $0.own && !$0.finished && $0.worked == 0 && $0.span.end <= now && picture.work?.block != $0.id }), !worked.contains(where: { $0.start < block.span.end && $0.end > block.span.start }) else { return [] }
            logged[block.id] = block.span; worked.append(DateInterval(start: block.span.start, end: block.span.end)); return [.logWork(block: block.id, title: block.title, span: block.span)]
        default:
            if let work = picture.work, let id = work.block {
                if work.running {
                    let whole = running.map { $0.from.addingTimeInterval($0.left) <= now } ?? false, from = running?.from ?? work.since, end = stop()
                    return [!whole && dice.chance(45) ? .pauseWork(block: id, title: work.title, since: from, at: end) : .finishWork(block: id, title: work.title, since: from, at: end)]
                }
                if dice.chance(60) { running = (now, max(60, work.remaining(at: now) ?? 3600)); lastBlock = id; return [.startWork(block: id, at: now)] }
                return [.finishWork(block: id, title: work.title, since: nil, at: now)]
            }
            guard let block = picture.blocks.first(where: { $0.movable && !$0.finished && $0.worked == 0 && $0.span.end > now }) else { return [] }
            if let going = running {
                // The Mac has ended it by itself; the iPhone tells its own hours all the same.
                let end = stop(), id = lastBlock; return [.finishWork(block: id, title: "", since: going.from, at: end)]
            }
            running = (now, block.span.duration); lastBlock = block.id
            let from = SyncSpan(start: now, end: now.addingTimeInterval(block.span.duration))
            return [.changeBlock(id: block.id, from: block.span, to: from), .startWork(block: block.id, at: now)]
        }
    }
    /// The stretch ends: when Ángel says or, before, when its time is over.
    func stop() -> Date {
        guard let going = running else { return now }
        let end = min(now, going.from.addingTimeInterval(going.left)); worked.append(DateInterval(start: going.from, end: max(going.from, end))); running = nil
        return end
    }
    /// Until it ends, also if the Mac had begun one by itself: joined, it answers at once and with nothing done (1250 and 1251, with the Mac busy).
    func pass() async { let desk: SyncDesk = organizer.sync!.desk; await desk.sync(); while desk.syncing { try? await Task.sleep(nanoseconds: 1_000_000) } }
    func desk() throws { try run("el Mac") { [self] in await pass() } }
    func change() throws {
        if fickle.chance(25) { away.toggle(); deaf = fickle.chance(50); note(away ? "sin Todoist" : "vuelve Todoist") }
        guard fickle.chance(35), let (order, before) = undoable else { return }
        // As the app does: the opposite, one more gesture.
        let back = order.undoing(at: now) ?? order.ops.compactMap { op -> SyncOp? in
            guard case let .deleteTask(id, title, due) = op else { return nil }
            // With all it had, as the app sends it (`Connection`): what the Mac never made has nothing else to come back from (1486).
            let was = before.tasks.first { $0.id == id }
            return .createTask(id: id, title: title, due: due, detail: SyncTaskDetail(project: was.flatMap { $0.project.isEmpty ? nil : $0.project }, priority: was.flatMap { $0.priority < 4 ? $0.priority : nil }, link: was?.link))
        }
        for text in written where "\(order.ops)".contains("\"\(text)\"") { binned.insert(text) }
        try ask(back); if fickle.chance(40) { try run("el iPhone") { [self] in await phone.sync() }; try desk() }
        // And sometimes again: the last one stands.
        if fickle.chance(30), !order.ops.contains(where: { if case .createTask = $0 { true } else { false } }) { try ask(order.ops); note("otra vez"); return undoable = nil }
        wished = before; undoable = nil; stats["deshacer", default: 0] += 1; note("deshacer \(order.ops)".replacingOccurrences(of: "SyncDomain.", with: ""))
    }
    func step() throws {
        if undoing { try change() }
        clock.now += Double(dice.chance(5) ? 3600 * (1 + dice.roll(8)) : 30 + dice.roll(900)) * 1000
        switch dice.roll(12) {
        case 0...4:
            // Its time over, the iPhone closes the block by itself as soon as it is looked at, before he can ask for anything else.
            if let going = running, going.from.addingTimeInterval(going.left) <= now { let end = stop(); try phone.perform([.finishWork(block: lastBlock, title: "", since: going.from, at: end)]); undoable = nil; note("el iPhone cierra \(lastBlock)") }
            let ops = gesture(); guard !ops.isEmpty else { return }
            let before = wished, order = try ask(ops); order.ops.forEach { wished.apply($0, at: now) }
            // The newest only: under it, the others would no longer be as they left them.
            undoable = order.ops.contains { switch $0 { case .completeTask, .setDue, .setTitle, .setPriority, .deleteTask, .createTask, .createBlock: false; default: true } } ? nil : (order, before)
            note("\(ops)".replacingOccurrences(of: "SyncDomain.", with: "")); stats["órdenes", default: 0] += 1
            if dice.chance(60) { try run("el iPhone") { [self] in await phone.sync() } }
        case 5, 6: try run("el iPhone") { [self] in await phone.sync() }
        case 7, 8, 9: try desk(); note("el Mac; Google \(google.live.compactMap { $0["summary"] as? String }.sorted()); avisos \(phone.notices.map(\.reason)); órdenes \(phone.pending.count)")
        // A session open when the app closes is paused until Ángel looks at it: its hours are then of another story.
        case 10: guard dice.chance(35), running == nil, organizer.openSession == nil else { return }; close(); spin(timeout: 0.02) { false }; root = try moment(); try open(); note("el Mac se reinicia"); stats["reinicios", default: 0] += 1
        default:
            guard !calm else { return }
            serial += 1
            // Ángel, in Google, in Todoist and with the Mac's own timer.
            switch dice.roll(5) {
            case 0: if let id = todoist.items.keys.sorted().randomElement(using: &dice) { binned.insert(todoist.items[id]!.title); todoist.edit(id) { $0?.title = "Fuera \(serial)" }; note("Todoist: \(id) → Fuera \(serial)") }
            case 1: if let id = todoist.items.keys.sorted().randomElement(using: &dice) { binned.insert(todoist.items[id]!.title); todoist.edit(id) { $0 = nil }; note("Todoist borra \(id)") }
            case 2: if let id = google.live.compactMap({ $0["id"] as? String }).filter({ $0 != "daily" }).sorted().randomElement(using: &dice) { binned.insert(google.events[id]!["summary"] as? String ?? ""); google.edit(id) { $0["summary"] = "Google \(serial)" }; note("Google: \(id) → Google \(serial)") }
            case 3: if organizer.openSession != nil { try? runtime.commands.finish(); note("Terminar, en el Mac") } else if let event = organizer.read(range).events.first(where: { !$0.allDay && CalendarDates.parse($0.end)! > now && $0.isOwn && OrganizerPlan.isBlock($0, kind: runtime.calendar.workKind($0)) }) { organizer.startBlock(event, focus: nil); note("Empezar, en el Mac: \(event.title)") }
            default: if let item = organizer.tasks.items.filter({ !$0.completed }).randomElement(using: &dice) { organizer.complete(item.id, settled: { _, _ in }, offer: false); note("Hecha, en el Mac: \(item.title)") }
            }
            try run("releer") { [self] in await organizer.refresh() }; runtime.calendar.syncNow(force: true); spin(timeout: 0.01) { false }
        }
        try kept()
    }
    func settle() throws {
        // What it reads began before the orders that now get to the Mac, and arrives after them (1117: the block just made was gone from the screen).
        rough = false; google.slow = 0.08
        // Its time over, the iPhone closes the block by itself as soon as it is looked at.
        if let going = running, going.from.addingTimeInterval(going.left) <= now { let end = stop(); try ask([.finishWork(block: lastBlock, title: "", since: going.from, at: end)]) }
        for round in 0..<5 {
            // The last ones find nothing on its way.
            if round == 3 { google.slow = 0 }
            try run("releer") { [self] in await organizer.refresh() }
            runtime.calendar.syncNow(force: true); spin(timeout: 0.03) { false }
            try run("los dos") { [self] in await phone.sync(); await pass(); await phone.sync(); await pass() }
        }
        // What the last one said.
        try run("el iPhone") { [self] in await phone.sync() }
    }
    func verify() throws {
        try kept()
        let tale = log.suffix(40).joined(separator: "\n"), picture = organizer.sync!.picture(), notices = phone.notices
        func fail(_ what: String) -> String { "\(what)\n\(tale)" }
        try need(phone.pending.isEmpty, fail("no ha llegado \(phone.pending.map(\.ops)) \(phone.waiting)"))
        try need(phone.picture == picture, fail("Mac e iPhone no acaban iguales"))
        // What the Mac shows is what Todoist and Google have.
        let there = todoist.items.values.map { "\($0.title) \($0.completed) \($0.priority) \($0.due?.date ?? "-")" }.sorted(), here = organizer.tasks.items.map { "\($0.title) \($0.completed) \($0.priority) \($0.due?.date ?? "-")" }.sorted()
        try need(there == here, fail("Todoist \(there)\nMac \(here)"))
        let sessions = google.live.filter { ($0["summary"] as? String)?.hasPrefix("Deep work") != true }
        let titles = todoist.items.values.map(\.title), blocks = sessions.compactMap { $0["summary"] as? String }
        let told = notices.flatMap { $0.order?.ops.map { "\($0)" } ?? [$0.title] }.joined(separator: " ")
        for text in written where !binned.contains(text) { try need(titles.contains(text) || blocks.contains(text) || told.contains("\"\(text)\""), fail("«\(text)» no está en ningún sitio; Google \(google.events.map { "\($0.key) \($0.value["status"] ?? "-") \($0.value["summary"] ?? "-")" }.sorted()); órdenes \(organizer.sync!.desk.inboxCount); el iPhone lo ve \(phone.picture.blocks.contains { $0.title == text })")) }
        try need(Set(titles).count == titles.count, fail("dos veces en Todoist: \(titles.sorted())"))
        // One session, one stretch of time: no two overlap.
        let records = runtime.sessions.records(), parts = records.flatMap { record -> [(DateInterval, String)] in
            guard let start = CalendarDates.parse(record.startedAt), let end = record.endedAt.flatMap(CalendarDates.parse), end > start else { return [] }
            return OrganizerPlan.worked(record, start: start, end: end, now: now).map { ($0, record.objective) }
        }.sorted { $0.0.start < $1.0.start }
        for (a, b) in zip(parts, parts.dropFirst()) { try need(b.0.start.timeIntervalSince(a.0.end) > -2, fail("la misma hora contada dos veces: \(a) \(b)")) }
        guard calm else { return }
        if undoing {
            let end = wished.tasks.map { "\($0.title) \($0.done) \($0.priority) \($0.due?.day ?? "-")" }.sorted()
            try need(there == end, fail("Todoist no acaba como se pidió: sobra \(Set(there).subtracting(end).sorted()), falta \(Set(end).subtracting(there).sorted()); avisos \(notices.map { "\($0.title): \($0.reason)" }); escrituras \(organizer.tasks.units.suffix(6).map { "\($0.id.suffix(4)) \($0.status) \($0.writes.map { "\($0.change) \($0.state) \(String(describing: $0.undo))" })" })"))
        }
        try need(notices.isEmpty, fail("solo, nada se rechaza; Google \(google.events.map { "\($0.key.prefix(8)) \($0.value["status"] ?? "-") \($0.value["summary"] ?? "-")" }.sorted()), el Mac ve \(organizer.read(range).events.map { "\($0.eventID.prefix(8)) \($0.title)" }.sorted()): \(notices.map { "\($0.title): \($0.reason) \($0.order!.ops)" }) \(organizer.tasks.units.filter { unit in notices.contains { unit.id.hasPrefix($0.id) } }.map { "\($0.id.suffix(3)) \($0.status) \($0.writes.map { "\($0.change) \($0.state) \(String(describing: $0.undo)) \($0.lastError ?? "")" })" })"))
        var sum = 0.0, until = Date.distantPast
        for part in worked.sorted(by: { $0.start < $1.start }) where part.end > until { sum += part.end.timeIntervalSince(max(until, part.start)); until = part.end }
        let open = organizer.openSession.map { OrganizerPlan.worked($0, start: now, end: now, now: now).reduce(0) { $0 + $1.duration } } ?? 0, running = running.map { min($0.left, now.timeIntervalSince($0.from)) } ?? 0
        let counted = parts.reduce(0) { $0 + $1.0.duration } + open
        try need(abs(counted - sum - running) < 130 * Double(max(1, worked.count + 1)), fail("\(Int(sum + running)) s trabajados y el Mac cuenta \(Int(counted)): \(parts)\n\(worked)"))
    }
}

@MainActor func organizerStoryChecks(_ root: URL, _ check: (String, Bool) throws -> Void, _ kinds: [(calm: Bool, undoing: Bool)] = [(true, false), (false, false), (true, true)]) throws {
    let environment = ProcessInfo.processInfo.environment, seeds = environment["SYNC_SEEDS"].flatMap(Int.init) ?? 8, from = environment["SYNC_FROM"].flatMap(Int.init) ?? 0
    for (calm, undoing) in kinds {
        var failures: [String] = [], stats: [String: Int] = [:]
        // 47 and 440: with the iPhone away, the Mac moved the blocks behind work that had already ended. 1021: «Lo hice», undone, and moved at once. 1058: deleted again while it was coming back. 1117: made and moved while a reading of before was on its way.
        for seed in Array(from..<from + seeds) + (environment["SYNC_SEEDS"] != nil ? [] : undoing ? [47, 440, 1021, 1058] : calm ? [1117] : []) { advanced("historia \(seed)")
            do {
                let story = try MacStory(seed, root, calm: calm, undoing: undoing); defer { story.close() }
                for _ in 0..<30 { try story.step() }
                try story.settle(); try story.verify(); stats.merge(story.stats, uniquingKeysWith: +)
            } catch { failures.append("semilla \(seed) \(undoing ? "deshaciendo" : calm ? "solo" : "con todo"): \((error as NSError).domain)") }
            if failures.count > 3 { break }
        }
        if undoing, stats["deshacer"] == nil { failures.append("ninguna deshizo nada") }
        if !failures.isEmpty { fputs(failures.map { String($0.prefix(9000)) }.joined(separator: "\n\n") + "\n", stderr) }
        print("mac stories", undoing ? "undoing" : "\(calm)", stats)
        try check(undoing ? "\(seeds) stories that take back what was just done, with Todoist away for a while: it ends as asked" : calm ? "\(seeds) stories of the iPhone's orders on the real organizer with Google, Todoist and the network failing: nothing lost, nothing twice, the hours once"
                       : "\(seeds) stories with refusals and changes on the Mac, in Google and in Todoist: nothing lost without saying it", failures.isEmpty)
    }
}

/// What Google refuses once the app has been closed and opened again: it is said once, on the device that asked, and until it has been read.
@MainActor func organizerRefusalChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var story = try MacStory(0, root.appendingPathComponent("start"), calm: true)
    let day = Calendar.current.startOfDay(for: story.now), no: () -> (applied: Bool, status: Int)? = { (false, 400) }, busy: () -> (applied: Bool, status: Int)? = { (false, 503) }
    func hour(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
    func span(_ a: Double) -> SyncSpan { SyncSpan(start: hour(a), end: hour(a + 2)) }
    func begin(_ name: String) throws { story.line.cut(); story.close(); story = try MacStory(0, root.appendingPathComponent(name), calm: true); story.rough = false; story.google.fate = busy; story.organizer.sync!.patience = 0.05; story.organizer.render() }
    /// Killed and opened again; `looking`: with the window in front of Ángel.
    func reopen(_ fate: @escaping () -> (applied: Bool, status: Int)?, looking: Bool = true, signedIn: Bool = true) throws {
        spin(timeout: 0.1) { false }; story.line.cut(); story.close(); story.google.fate = fate
        try story.open(signedIn: signedIn, atOnce: true); story.organizer.refusalSeconds = 60
        if looking { look() }
    }
    func look() { story.app.shell.windowVisible = true; story.app.shell.applicationActive = true; story.organizer.render() }
    func notice() -> String { story.app.shell.notice }
    func there(_ id: String) -> Date? { (story.google.events[id]?["start"] as? [String: Any]).flatMap { $0["dateTime"] as? String }.flatMap(CalendarDates.parse) }
    func shown(_ id: String) -> Date? { story.organizer.event(id).flatMap { CalendarDates.parse($0.start) } }
    func round() throws { for _ in 0..<2 { try story.run("los dos") { await story.phone.sync(); await story.pass(); await story.phone.sync() } } }
    /// The Mac takes the order back by itself, and a pass asked for meanwhile joins the one under way without waiting for its photo: the iPhone looks
    /// again until it hears, and once more, for it is said once.
    func hear() throws { for _ in 0..<40 where story.phone.notices.isEmpty { try round(); spin(timeout: 0.05) { false } }; try round() }
    let moved = "Google no movió «Bloque 1» (hoy a las 16:00): Google rechazó el cambio (400)."

    try begin("mac"); defer { story.line.cut(); story.close() }
    story.organizer.changeBlock("block1", start: hour(16), end: hour(18))
    try reopen(no); spin(timeout: 3) { notice() == moved && shown("block1") == hour(13) }
    try check("refused after reopening: the notice says which block and what was not saved, and the block is where Google has it", notice() == moved && shown("block1") == hour(13))
    story.app.shell.view.frame.size = NSSize(width: 1280, height: 800); try snapshot(story.app.shell.view, root.appendingPathComponent("refused-after-reopening.png"))
    try reopen({ nil }, looking: false); spin(timeout: 0.6) { false }; spin(timeout: 3) { shown("block1") == hour(13) }
    let unseen = notice(); look()
    try check("closed without having seen it, it is said the next time, when he is looking", unseen.isEmpty && notice() == moved && there("block1") == hour(13))
    story.app.shell.undoNotice(); spin(timeout: 3) { there("block1") == hour(16) }
    try check("«Reintentar» asks for the same hours again", there("block1") == hour(16) && shown("block1") == hour(16))
    try reopen({ nil }); spin(timeout: 0.6) { false }
    try check("and it is not said twice", notice().isEmpty)

    try begin("read")
    let id = try story.runtime.calendar.createInBackground(CalendarEvent(calendarID: "work", title: "Cena", start: CalendarDates.text(hour(20)), end: CalendarDates.text(hour(21))), done: { _ in })!.eventID
    _ = try story.runtime.calendar.removeInBackground(story.organizer.event("block2")!, done: { _ in })
    try reopen(no, looking: false); spin(timeout: 3) { shown(id) == nil && shown("block2") != nil && story.runtime.calendar.refusals.count == 2 }
    story.organizer.refusalSeconds = 0.2; look(); let first = notice(); spin(timeout: 3) { !notice().isEmpty && notice() != first }; let second = notice(); spin(timeout: 3) { notice().isEmpty }
    try check("several, one after the other, each until it has been read", [first, second].sorted().map { $0.components(separatedBy: ":")[0] } == ["Google no creó «Cena» (hoy a las 20", "Google no quitó «Bloque 2» (hoy a las 16"] && notice().isEmpty)
    try reopen({ nil }); spin(timeout: 3) { !notice().isEmpty }; let still = notice(); story.app.shell.undoNotice()
    let back = story.organizer.screen.blockEditor?.written.title; story.organizer.screen.blockEditor?.onCancel(); try reopen({ nil }); spin(timeout: 0.3) { false }
    try check("read, they are gone for good, but for what he wrote, that waits until he takes it", still.hasPrefix("Google no creó «Cena»") && back == "Cena" && notice().isEmpty)

    try begin("phone"); try round()
    let lot = try story.ask([.changeBlock(id: "block1", from: span(13), to: span(17)), .changeBlock(id: "block2", from: span(16), to: span(20))]); try round()
    let believed = story.phone.outcome(of: lot.id) == .done
    story.google.edit("block1") { $0["summary"] = "Otro nombre" }
    try reopen({ nil }); spin(timeout: 3) { there("block2") == hour(20) && shown("block1") == hour(13) }; spin(timeout: 0.5) { false }; try round(); spin(timeout: 3) { there("block2") == hour(16) }; try hear()
    try check("an order of the iPhone refused after reopening goes back whole, and the iPhone says so once; the Mac does not repeat it",
              believed && story.phone.notices.map(\.id) == [lot.id] && there("block1") == hour(13) && there("block2") == hour(16) && notice().isEmpty)
    try story.phone.dismiss(lot.id); try reopen({ nil }); try round()
    try check("nor is it said again once seen there", story.phone.notices.isEmpty && notice().isEmpty)

    // The list of a block is only here: it goes back with what Google did not accept.
    func task(_ n: Int) -> String { story.organizer.tasks.items.first { $0.originID == "t\(n)" }!.id }
    func fill(_ block: String, _ n: Int) { story.organizer.state.blockTasks[block] = [BlockTask(taskID: task(n), minutes: 25)]; story.organizer.saveState(); story.organizer.render() }
    func list(_ block: String) -> [BlockTask] { story.organizer.state.blockTasks[block] ?? [] }
    func text(_ title: String, _ n: Int) -> SyncBlockText { SyncBlockText(title: title, tasks: [SyncBlockTask(id: task(n), title: "Tarea \(n)")]) }
    func called(_ title: String) -> [String] { story.google.live.filter { $0["summary"] as? String == title }.compactMap { $0["id"] as? String } }
    for closed in [false, true] {
        try begin("twice-\(closed)"); story.google.fate = { nil }; try reopen({ nil }, looking: false); spin(timeout: 0.8) { false }
        fill("block1", 1); let before = list("block1"); try round()
        if closed { story.google.fate = busy; story.organizer.sync!.patience = 0.05 }
        story.google.edit("block1") { $0["location"] = "Aula" }; story.google.blind = !closed
        let swap = try story.ask([.removeBlock(id: "block1", title: "Bloque 1", span: span(13), tasks: text("", 1).tasks), .changeBlock(id: "block2", from: span(16), to: span(20))]); try round()
        var waits = true
        if closed {
            // On disk without the block, and then nothing can be read.
            spin(timeout: 0.8) { false }; story.google.blind = true
            try reopen({ nil }, looking: false); spin(timeout: 5) { there("block2") == hour(20) }; spin(timeout: 0.5) { false }; try round()
            waits = there("block2") == hour(20) && called("Bloque 1") == ["block1"] && story.phone.notices.isEmpty
            story.google.blind = false; try reopen({ nil }, looking: false)
        }
        spin(timeout: 5) { there("block2") == hour(16) }; try hear(); spin(timeout: 0.3) { false }
        try check("Google keeps a block that was to go\(closed ? ", and says so after reopening" : ""): it is one, the same, with its list, and the rest of the order goes back once that is known",
                  waits && called("Bloque 1") == ["block1"] && there("block2") == hour(16) && list("block1") == before && story.phone.notices.map(\.id) == [swap.id])
    }

    try begin("lists"); fill("block1", 1); fill("block2", 1); fill("block3", 4); try round()
    let own = list("block3"), had = list("block1")
    try story.ask([.editBlock(id: "block1", at: hour(13), from: text("Bloque 1", 1), to: text("Estudiar", 2))])
    try story.ask([.editBlock(id: "block2", at: hour(16), from: text("Bloque 2", 1), to: text("Leer", 2))]); try round()
    let changed = list("block1").map(\.taskID) == [task(2)] && list("block2").map(\.taskID) == [task(2)]
    story.organizer.state.blockTasks["block2"]!.append(BlockTask(taskID: task(3), minutes: 0)); story.organizer.saveState()
    story.organizer.deleteBlock("block3"); let left = list("block3").isEmpty
    for block in ["block1", "block2", "block3"] { story.google.edit(block) { $0["location"] = "Aula" } }
    try reopen({ nil }, looking: false); spin(timeout: 5) { list("block1") == had && list("block3") == own }; try round()
    try check("a name refused after reopening takes the block's tasks back with it", changed && list("block1") == had && called("Bloque 1") == ["block1"])
    try check("…but not over a list changed since", list("block2").map(\.taskID) == [task(2), task(3)] && called("Bloque 2") == ["block2"])
    try check("and a block Ángel took away and Google kept has its tasks again", left && list("block3") == own && shown("block3") == hour(19))

    // Taken away with Google not answering and brought back with «Deshacer», with another task; then Google, where it had changed, says no to the first.
    for closed in [false, true] {
        try begin("undone-\(closed)"); story.google.fate = { nil }; try reopen({ nil }, looking: false); spin(timeout: 0.8) { false }
        fill("block1", 1); try story.runtime.calendar.setKind("shallow", event: story.organizer.event("block1")!, otherSessionRuns: true); story.google.fate = busy
        story.organizer.deleteBlock("block1"); spin(timeout: 0.2) { false }; let went = shown("block1") == nil
        story.app.shell.undoLast(); spin(timeout: 0.2) { false }
        func twins() -> [String] { story.organizer.reading.events.filter { $0.title == "Bloque 1" }.map(\.eventID) }
        let copy = twins(); if let copy = copy.first { fill(copy, 2) }; let filled = list(copy.first ?? "").map(\.taskID) == [task(2)]
        story.google.edit("block1") { $0["location"] = "Aula" }
        if closed { try reopen({ nil }, looking: false) } else { story.google.fate = { nil } }
        spin(timeout: 5) { called("Bloque 1") == ["block1"] && twins() == ["block1"] && list("block1").map(\.taskID) == [task(2)] }; spin(timeout: 0.5) { false }
        try check("a block brought back while its removal waited is one, the same, with what was put in it since, if Google kept it\(closed ? ", also after reopening" : "")",
            went && filled && copy.count == 1 && copy != ["block1"] && called("Bloque 1") == ["block1"] && twins() == ["block1"] && shown("block1") == hour(13) && list("block1").map(\.taskID) == [task(2)])
        try check("…and of the same kind\(closed ? ", reopened" : "")", story.organizer.event("block1").map(story.runtime.calendar.workKind) == "shallow")
        guard closed else { continue }
        // Its notice has not been read yet, and the block changes again: what was in it is still there.
        try round(); try story.ask([.editBlock(id: "block1", at: hour(13), from: text("Bloque 1", 2), to: text("Estudiar", 2))]); try round(); spin(timeout: 0.5) { false }
        try check("…and another change before its notice is read leaves its tasks", called("Estudiar") == ["block1"] && list("block1").map(\.taskID) == [task(2)])
    }

    // The hours of a session: on opening again its write is seen in the queue, and Google refuses it afterwards.
    try begin("hours"); try story.runtime.commands.start(objective: "Suelta"); story.clock.now += 1_200_000; try story.runtime.commands.finish(); spin(timeout: 0.5) { false }
    try reopen(no, looking: false); spin(timeout: 5) { !story.runtime.calendar.syncConflicts.isEmpty }; spin(timeout: 0.3) { false }
    let owed = story.runtime.calendar.syncConflicts
    try check("a session's hours that Google refuses after reopening are in «Por resolver»", owed.map(\.title) == ["Suelta"] && owed.first?.choices == [.leave, .apart] && called("Deep work · Suelta").isEmpty)
    // Google says no again: it is back there, and is not lost in silence.
    if let one = owed.first { try story.runtime.calendar.resolveSyncConflict(one, .apart); try? story.runtime.replay() }
    spin(timeout: 5) { !story.runtime.calendar.syncConflicts.isEmpty }; spin(timeout: 0.3) { false }
    let twice = story.runtime.calendar.syncConflicts
    try check("…also if Google refuses again what he chose there", twice.map(\.title) == ["Suelta"] && called("Deep work · Suelta").isEmpty)
    story.google.fate = { nil }; if let one = twice.first { try story.runtime.calendar.resolveSyncConflict(one, .apart); try? story.runtime.replay() }
    spin(timeout: 5) { called("Deep work · Suelta").count == 1 }; spin(timeout: 0.5) { false }
    try check("…and resolved there they are in Google, once", called("Deep work · Suelta").count == 1 && story.runtime.calendar.syncConflicts.isEmpty && story.runtime.calendar.refusals.isEmpty)

    // Deleted, closed before Google answers, and refused.
    try begin("deleted"); story.google.fate = { nil }; try reopen({ nil }, looking: false)
    try story.runtime.commands.start(objective: "Sobra"); story.clock.now += 1_200_000; try story.runtime.commands.finish(); spin(timeout: 5) { called("Deep work · Sobra").count == 1 }; spin(timeout: 0.3) { false }
    story.google.fate = busy; if let record = story.runtime.sessions.records().first(where: { $0.objective == "Sobra" }) { _ = try story.runtime.history.delete(id: record.id) }; spin(timeout: 0.5) { false }
    try reopen(no, looking: false); spin(timeout: 15) { !story.runtime.calendar.syncConflicts.isEmpty && called("Deep work · Sobra").count == 1 }; spin(timeout: 0.3) { false }
    let stays = story.runtime.calendar.syncConflicts
    try check("a deleted session whose event Google kept is in «Por resolver» (\(stays.map { "\($0.title) \($0.deleting) \($0.choices)" }), \(called("Deep work · Sobra").count))", stays.map(\.title) == ["Sobra"] && stays.first?.deleting == true && stays.first?.choices == [.leave, .remove] && called("Deep work · Sobra").count == 1)
    story.google.fate = { nil }; if let one = stays.first { try story.runtime.calendar.resolveSyncConflict(one, .remove); try? story.runtime.replay() }
    spin(timeout: 5) { called("Deep work · Sobra").isEmpty }; spin(timeout: 0.5) { false }
    try check("…and goes when he says so", called("Deep work · Sobra").isEmpty && story.runtime.calendar.syncConflicts.isEmpty)

    try begin("claude")
    try story.run("Claude") { _ = try? await story.organizer.orders().desk.submit([.changeBlock(id: "block1", from: span(13), to: span(16))], id: "plan", title: "Organizar la tarde") }
    let whole = "No se ha guardado «Organizar la tarde»: Google rechazó el cambio (400)."
    try reopen(no, looking: false); spin(timeout: 3) { notice() == whole && shown("block1") == hour(13) }
    let arrived = notice(); try reopen({ nil }, looking: false); spin(timeout: 0.6) { false }
    let before = notice(); story.organizer.refusalSeconds = 0.2; look(); let again = notice(); spin(timeout: 3) { notice().isEmpty }
    try check("one of Claude's is said on the Mac by its name, and again if the app is closed before it is read", arrived == whole && before.isEmpty && again == whole && notice().isEmpty)
    try reopen({ nil }); spin(timeout: 0.6) { false }
    try check("read, it is not said again, and nothing of it is in Google", notice().isEmpty && there("block1") == hour(13))

    try begin("since")
    story.organizer.changeBlock("block1", start: hour(16), end: hour(18))
    try reopen(no, looking: false); spin(timeout: 3) { !story.runtime.calendar.refusals.isEmpty && shown("block1") == hour(13) }
    story.google.fate = busy; look(); let offered = notice() == moved && story.app.shell.offers
    story.organizer.changeBlock("block1", start: hour(19), end: hour(21)); story.app.shell.undoNotice()
    let kept = notice(); story.google.fate = { nil }; spin(timeout: 5) { there("block1") == hour(19) }; spin(timeout: 0.3) { false }
    try check("«Reintentar» does not go over a later move of the same block (\(kept))", offered && kept == "«Bloque 1» ha cambiado después: se queda como está." && there("block1") == hour(19) && shown("block1") == hour(19))

    try begin("signed-out")
    story.organizer.changeBlock("block1", start: hour(16), end: hour(18))
    story.keys.value = nil; try reopen({ nil }, signedIn: false); spin(timeout: 0.6) { false }
    let queue = String(decoding: try Data(contentsOf: story.root.appendingPathComponent("Calendar/google-calendar-outbox.json")), as: UTF8.self)
    try check("with Google signed out nothing is refused: the change waits on disk and the bar asks him to sign in", story.organizer.screen.barNotice == .reconnect
        && notice().isEmpty && queue.contains("\"block1\"") && !queue.contains("\"refused\"") && there("block1") == hour(13))
}

/// Todoist takes a change and does not answer: the blocks and the other orders go on, the iPhone knows at once which are in, and nothing is given as done
/// nor lost.
@MainActor func organizerSlowListChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var story = try MacStory(0, root.appendingPathComponent("start"), calm: true); defer { story.todoist.mute = false; story.line.cut(); story.close() }
    let day = Calendar.current.startOfDay(for: story.now)
    func span(_ a: Double) -> SyncSpan { SyncSpan(start: day.addingTimeInterval(a * 3600), end: day.addingTimeInterval((a + 1) * 3600)) }
    func begin(_ name: String) throws { story.close(); story = try MacStory(0, root.appendingPathComponent(name), calm: true); story.rough = false; story.organizer.sync!.listPatience = 0.3; try round() }
    func round() throws { try story.run("los dos") { await story.phone.sync(); await story.pass(); await story.phone.sync() } }
    func starts(_ title: String) -> [Date] { story.google.live.filter { $0["summary"] as? String == title }.compactMap { ($0["start"] as? [String: Any])?["dateTime"] as? String }.compactMap(CalendarDates.parse) }
    func there(_ title: String) -> [TaskItem] { story.todoist.items.values.filter { $0.title == title } }
    func task(_ n: Int) -> SyncTask { story.phone.picture.tasks.first { $0.title == "Tarea \(n)" }! }
    let list = "Todoist tarda en contestar"
    /// A task with its block, a date, a block alone and a task done, one after the other.
    func ask() throws -> [SyncOrder] {
        let date = task(1), done = task(3)
        return [try story.ask([.createTask(id: "nueva", title: "Nueva", due: nil), .createBlock(id: "nuevab", title: "Nueva", span: span(22), tasks: [SyncBlockTask(id: "nueva", title: "Nueva")])]),
                try story.ask([.setDue(task: date.id, from: date.due, to: SyncDue(day: OrganizerFixture.day(story.now, 3)))]),
                try story.ask([.changeBlock(id: "block3", from: SyncSpan(start: span(19).start, end: span(20).end), to: SyncSpan(start: span(20).start, end: span(21).end))]),
                try story.ask([.completeTask(id: done.id, done: true)])]
    }
    func waiting(_ orders: [SyncOrder]) -> [Bool] { orders.map { order in story.phone.pending.contains { $0.id == order.id } } }
    func whole(_ orders: [SyncOrder]) -> Bool {
        waiting(orders) == [false, false, false, false] && story.phone.notices.isEmpty && there("Nueva").count == 1 && starts("Nueva") == [span(22).start] && starts("Bloque 3") == [span(20).start]
            && there("Tarea 1").first?.due?.date == OrganizerFixture.day(story.now, 3) && there("Tarea 3").first?.completed == true
    }

    try begin("answers"); story.todoist.mute = true
    var orders = try ask(), from = Date(); try round()
    let took = Date().timeIntervalSince(from), first = waiting(orders), why = story.phone.waiting
    try check("lists: a silent one holds nobody else: the blocks are in Google and the iPhone knows it (\(Int(took * 1000)) ms, \(first), \(why.values.sorted()))",
              inTime(took, under: 3) && first == [true, true, false, true] && starts("Nueva") == [span(22).start] && starts("Bloque 3") == [span(20).start] && [0, 1, 3].allSatisfy { why[orders[$0].id] == list })
    from = Date(); try round(); try round()
    try check("lists: …nor is anything given as done for asking again (\(Int(Date().timeIntervalSince(from) * 1000)) ms)", waiting(orders) == first && story.phone.notices.isEmpty && there("Nueva").isEmpty)
    story.todoist.mute = false
    // Nobody asks: the Mac goes on by itself as soon as it answers.
    let alone = spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; try story.run("el iPhone") { await story.phone.sync() }
    try check("lists: …and as soon as it answers all of it goes in by itself, once (\(waiting(orders)))", alone && whole(orders))

    // It answers no: the block goes with its task, and he is told.
    try begin("refuses"); story.todoist.mute = true; orders = try ask(); try round()
    let placed = starts("Nueva").count == 1; story.todoist.fate = { (false, .rejected(status: 403, message: "no")) }; story.todoist.mute = false
    spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; try round()
    try check("lists: refused after a while, it is said and nothing of it stays (\(story.phone.notices.count), \(waiting(orders)))", placed && waiting(orders) == [false, false, false, false]
        && Set(story.phone.notices.map(\.id)) == Set([0, 1, 3].map { orders[$0].id }) && starts("Nueva").isEmpty && starts("Bloque 3") == [span(20).start] && there("Nueva").isEmpty)

    // Taken back on the iPhone while it is silent.
    try begin("undone"); story.todoist.mute = true
    let made = try story.ask([.createTask(id: "ida", title: "Ida", due: nil)]); try round()
    let back = try story.ask([.deleteTask(id: "ida", title: "Ida", due: nil)]); try round(); try round()
    let held = waiting([made, back]) == [true, true]; story.todoist.mute = false
    spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; try round()
    try check("lists: taken back while it was silent, in the end there is none and nobody is told off (\(story.phone.notices.map(\.reason)))",
              held && waiting([made, back]) == [false, false] && story.phone.notices.isEmpty && there("Ida").isEmpty && !story.organizer.tasks.items.contains { $0.title == "Ida" })

    // Undone while it still waited behind a change of the Mac: it was written nowhere, and it is not made afterwards.
    try begin("behind"); story.todoist.mute = true; let one = task(1)
    story.organizer.edit(one.id, [.setTitle("Otro nombre")]); spin(timeout: 0.1) { false }
    let moved = try story.ask([.setDue(task: one.id, from: one.due, to: SyncDue(day: OrganizerFixture.day(story.now, 4)))]); try round()
    let unmoved = try story.ask([.setDue(task: one.id, from: SyncDue(day: OrganizerFixture.day(story.now, 4)), to: one.due)]); try round()
    let kept = waiting([moved, unmoved]); story.todoist.mute = false
    spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; try round(); spin(timeout: 0.2) { false }
    try check("lists: undone behind a change of the Mac, it ends as it was (\(kept), \(there("Otro nombre").first?.due?.date ?? "-"), \(story.phone.notices.map(\.reason)))",
              kept == [true, true] && waiting([moved, unmoved]) == [false, false] && there("Otro nombre").count == 1 && there("Otro nombre").first?.due == nil && story.phone.notices.isEmpty)

    // Deleted on the Mac while its creation waited: it does not come back when the order is looked at again.
    try begin("deleted"); story.todoist.mute = true
    let brief = try story.ask([.createTask(id: "breve", title: "Breve", due: nil)]); try round()
    let seen = story.organizer.tasks.item(id: "breve") != nil; story.organizer.edit("breve", [.delete]); story.todoist.mute = false
    spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; try round(); spin(timeout: 5) { there("Breve").isEmpty }; try round(); spin(timeout: 0.2) { false }
    try check("lists: deleted on the Mac meanwhile, it does not come back (\(there("Breve").count), \(story.phone.notices.map(\.reason)))",
              seen && waiting([brief]) == [false] && there("Breve").isEmpty && story.organizer.tasks.item(id: "breve") == nil && story.phone.notices.isEmpty)

    // Deleted on the iPhone, brought back, and that undone: it ends deleted, whether its list answered in between or not.
    for (name, away, deaf) in [("revived", false, false), ("revived-away", true, false), ("revived-deaf", true, true)] {
        try begin(name); let old = task(3)
        if away { story.todoist.fate = { (false, .network("sin red")) } }; if deaf { story.todoist.deaf = { true } }
        _ = try story.ask([.deleteTask(id: old.id, title: old.title, due: old.due)]); try round(); try round()
        let again = try story.ask([.createTask(id: old.id, title: old.title, due: old.due)]); try round(); if !away { try round() }
        let between = there("Tarea 3").count
        try story.phone.undo(again.id); try round(); story.todoist.fate = { nil }; story.todoist.deaf = { false }
        spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; for _ in 0..<3 { try story.run("releer") { await story.organizer.refresh() }; try round(); spin(timeout: 0.2) { false } }
        try check("lists: deleted, brought back and that undone, it is deleted (\(name): \(between), \(there("Tarea 3").count), \(story.phone.notices.map(\.reason)))", between == 1 && there("Tarea 3").isEmpty && !story.organizer.tasks.items.contains { $0.title == "Tarea 3" } && story.phone.notices.isEmpty)
    }
    // The same with a day: put there, put back, and that undone, all while its list does not answer.
    try begin("day-away"); let moving = task(3), later = SyncDue(day: OrganizerFixture.day(story.now, 5)); story.todoist.fate = { (false, .network("sin red")) }
    _ = try story.ask([.setDue(task: moving.id, from: moving.due, to: later)]); try round(); try round()
    let undoing = try story.ask([.setDue(task: moving.id, from: later, to: moving.due)]); try round(); try story.phone.undo(undoing.id); try round(); story.todoist.fate = { nil }
    spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; for _ in 0..<3 { try story.run("releer") { await story.organizer.refresh() }; try round(); spin(timeout: 0.2) { false } }
    try check("lists: a day put back while its list was silent, and that undone, is the first one (\(there("Tarea 3").first?.due?.date ?? "-"))", there("Tarea 3").first?.due?.date == later.day && story.phone.notices.isEmpty)

    // A block of tomorrow begun tonight on the iPhone, with the Mac asleep until the next morning: it is of yesterday by then, and what was worked counts.
    let night = day.addingTimeInterval(21.5 * 3600), tomorrow = SyncSpan(start: span(33).start, end: span(34).end), tonight = SyncSpan(start: night, end: night.addingTimeInterval(2 * 3600))
    for (name, stopped, minutes) in [("overnight", nil, 120), ("overnight-paused", night.addingTimeInterval(1800), 30)] as [(String, Date?, Int)] {
        try begin(name); story.clock.now = night.timeIntervalSince1970 * 1000
        _ = try story.ask([.changeBlock(id: "block3", from: SyncSpan(start: span(19).start, end: span(20).end), to: tomorrow)]); try round(); try round(); let put = starts("Bloque 3") == [tomorrow.start]
        var orders = [try story.ask([.changeBlock(id: "block3", from: tomorrow, to: tonight), .startWork(block: "block3", at: night)])]
        if let stopped { story.clock.now = stopped.timeIntervalSince1970 * 1000; orders.append(try story.ask([.pauseWork(block: "block3", title: "Bloque 3", since: night, at: stopped)])) }
        try story.run("el iPhone") { await story.phone.sync() }; story.clock.now = day.addingTimeInterval(32.5 * 3600).timeIntervalSince1970 * 1000
        for _ in 0..<4 { try round(); spin(timeout: 0.2) { false } }
        let counted = story.runtime.sessions.records().filter { $0.objective.contains("Bloque 3") }.map { Int(($0.elapsedMs / 60_000).rounded()) }
        let end = story.google.live.filter { $0["summary"] as? String == "Bloque 3" }.compactMap { ($0["end"] as? [String: Any])?["dateTime"] as? String }.compactMap(CalendarDates.parse)
        // Over, its event has the hours that were worked, as any session that ends before its time.
        try check("lists: a block of another day begun last night counts the next morning, and does not grow (\(name): \(counted), \(end.map { Int($0.timeIntervalSince(night) / 60) }), \(story.phone.notices.map(\.reason)))",
                  put && waiting(orders).allSatisfy { !$0 } && story.phone.notices.isEmpty && starts("Bloque 3") == [night] && end == [night.addingTimeInterval(Double(minutes) * 60)] && counted == [minutes] && story.organizer.openSession == nil)
    }
    // Begun before midnight and paused after it: it is still paused when the Mac wakes, with its minutes.
    try begin("midnight"); let eve = day.addingTimeInterval(23.5 * 3600), stop = eve.addingTimeInterval(3000); story.clock.now = eve.timeIntervalSince1970 * 1000
    var both = [try story.ask([.changeBlock(id: "block3", from: SyncSpan(start: span(19).start, end: span(20).end), to: SyncSpan(start: eve, end: eve.addingTimeInterval(7200))), .startWork(block: "block3", at: eve)])]
    story.clock.now = stop.timeIntervalSince1970 * 1000; both.append(try story.ask([.pauseWork(block: "block3", title: "Bloque 3", since: eve, at: stop)]))
    try story.run("el iPhone") { await story.phone.sync() }; story.clock.now += 1_200_000; for _ in 0..<4 { try round(); spin(timeout: 0.2) { false } }
    let worked = story.runtime.sessions.records().filter { $0.objective.contains("Bloque 3") }.reduce(0) { $0 + $1.elapsedMs } + story.runtime.sessions.snapshot().elapsedMs
    try check("lists: begun before midnight and paused after it, it waits paused (\(story.organizer.openSession?.phase ?? "-"), \(Int((worked / 60_000).rounded())), \(story.phone.notices.map(\.reason)))",
              waiting(both).allSatisfy { !$0 } && story.phone.notices.isEmpty && story.organizer.openSession?.phase == "paused" && Int((worked / 60_000).rounded()) == 50)
    try story.runtime.commands.finish()

    // One of three weeks from now, brought to this moment and begun: it is still there when it is looked for.
    try begin("far"); let far = SyncSpan(start: span(21 * 24 + 10).start, end: span(21 * 24 + 11).end)
    _ = try story.ask([.createBlock(id: "lejos", title: "Lejano", span: far, tasks: [])]); try round(); try round(); let away = starts("Lejano") == [far.start]
    let moment = Date(timeIntervalSince1970: (story.now.timeIntervalSince1970 / 60).rounded(.down) * 60)
    let near = try story.ask([.changeBlock(id: "lejos", from: far, to: SyncSpan(start: moment, end: moment.addingTimeInterval(7200))), .startWork(block: "lejos", at: moment)])
    for _ in 0..<3 { try round(); spin(timeout: 0.2) { false } }
    try check("lists: a block of three weeks from now is brought here and begun (\(starts("Lejano").count), \(story.phone.notices.map(\.reason)))",
              away && waiting([near]) == [false] && story.phone.notices.isEmpty && starts("Lejano") == [moment] && story.organizer.openSession?.phase == "running")
    try story.runtime.commands.finish()

    // Opened with it silent from the first reading: the tasks of the last time are there, and the blocks go on. Nobody asks the Mac: its
    // first look is too soon, and it looks again.
    try begin("opened"); story.close(); story.todoist.blank = true
    let block = try story.ask([.changeBlock(id: "block3", from: SyncSpan(start: span(19).start, end: span(20).end), to: SyncSpan(start: span(20).start, end: span(21).end))])
    try story.run("el iPhone") { await story.phone.sync() }
    try story.open(blank: true); story.organizer.sync!.listPatience = 1; from = Date()
    let went = spin(timeout: 20) { starts("Bloque 3") == [span(20).start] }; try round()
    try check("lists: silent since the app opened, a block is moved all the same (\(Int(Date().timeIntervalSince(from) * 1000)) ms)", went && waiting([block]) == [false] && story.phone.picture.tasks.count == 5)
    story.todoist.blank = false; try story.wait("leer") { story.organizer.tasks.refreshedAt != nil && !story.organizer.refreshing }

    // Another list is the silent one: only what is for it waits, in the Mac's gestures, in the iPhone's orders and when reading.
    try begin("other"); let board = BoardDouble(); story.close(); story.others = [board]; try story.open(); story.organizer.sync!.listPatience = 0.3; try round()
    defer { board.mute = false; board.blank = false }
    let card = story.phone.picture.tasks.first { $0.title == "Del tablero" }!; board.mute = true; from = Date()
    let theirs = try story.ask([.setTitle(task: card.id, from: card.title, to: "Otro título")]), ours = try ask(); try round()
    let done = waiting([theirs]) + waiting(ours), told = story.phone.waiting[theirs.id]
    try check("lists: with Notion silent, what is for Todoist goes in at once (\(Int(Date().timeIntervalSince(from) * 1000)) ms, \(done), \(told ?? "-"))", done == [true, false, false, false, false] && whole(ours) && told == "Notion W tarda en contestar")
    story.organizer.edit(story.organizer.tasks.items.first { $0.originID == "t4" }!.id, [.setTitle("Desde el Mac")])
    let here = spin(timeout: 3) { there("Desde el Mac").count == 1 }
    try check("lists: …also what is done on the Mac", here && board.item.title == "Del tablero")
    // One of Todoist that is no longer seen, and the iPhone asks for it again: it is not put behind Notion.
    story.todoist.mute = true; let last = story.organizer.tasks.items.first { $0.originID == "t0" }!; story.organizer.edit(last.id, [.delete])
    let late = try story.ask([.setDue(task: last.id, from: last.due.map { SyncDue(day: $0.date) }, to: SyncDue(day: OrganizerFixture.day(story.now, 2)))]); try round(); story.todoist.mute = false
    story.organizer.edit(story.organizer.tasks.items.first { $0.originID == "t2" }!.id, [.setTitle("Detrás")])
    try check("lists: …nor what comes behind a task that is gone", spin(timeout: 3) { there("Detrás").count == 1 && there("Tarea 0").isEmpty } && board.item.title == "Del tablero")
    board.mute = false; spin(timeout: 5) { story.organizer.sync!.desk.inboxCount == 0 }; try round(); for notice in story.phone.notices where notice.id == late.id { try story.phone.dismiss(notice.id) }
    try check("lists: …and what was for Notion, as soon as it answers", waiting([theirs]) == [false] && board.item.title == "Otro título" && story.phone.notices.isEmpty)
    board.blank = true; Task { await story.organizer.refresh() }; spin(timeout: 0.1) { false }; story.todoist.edit("t1") { $0?.title = "Cambiada fuera" }; Task { await story.organizer.tasks.refresh(now: story.now) }
    let fresh = spin(timeout: 3) { story.organizer.tasks.items.contains { $0.title == "Cambiada fuera" } }; board.blank = false; try story.wait("leer") { !story.organizer.refreshing }
    try check("lists: …and Todoist is read while Notion does not answer", fresh)

    // Closed meanwhile, with its request never answered: it was on disk.
    try begin("closed"); story.todoist.mute = true; let lost = story.todoist.ear; defer { lost.shut = false }; orders = try ask(); try round()
    story.close(); story.todoist.ear = .init(); try story.open(); story.organizer.sync!.listPatience = 0.3
    for _ in 0..<3 { try round() }
    try check("lists: closed while it was silent, nothing is lost nor twice (\(waiting(orders)), \(there("Nueva").count), \(story.phone.notices.map(\.reason)))", whole(orders))
}

/// What Ángel does on the Mac is on disk before it shows, with Todoist not answering and the app dying at the worst moment: opened again it all goes on, once.
@MainActor func organizerKeptChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var story = try MacStory(0, root.appendingPathComponent("start"), calm: true), ears: [TodoistDouble.Ear] = []
    defer { story.close(); ears.forEach { $0.shut = false } }
    func begin(_ name: String) throws { story.close(); story = try MacStory(0, root.appendingPathComponent(name), calm: true); story.rough = false; ears.append(story.todoist.ear); story.todoist.mute = true
        try story.wait("los bloques") { story.organizer.render(); return story.organizer.event("block1") != nil }
    }
    func there(_ title: String) -> [TaskItem] { story.todoist.items.values.filter { $0.title == title } }
    func task(_ n: Int) -> TaskItem { story.organizer.tasks.items.first { $0.originID == "t\(n)" }! }
    func quiet() -> Bool { !story.organizer.refreshing && story.organizer.tasks.moving.isEmpty }
    func file() -> URL { story.root.appendingPathComponent("Organizer/tasks-en-camino.json") }
    func day(_ n: Int) -> String { OrganizerFixture.day(story.now, n) }

    // The first one has left and has no answer; the others wait behind it, and it dies in the same instant as the last.
    try begin("gestures"); let organizer = story.organizer
    organizer.edit(task(1).id, [.setTitle("Otro nombre")]); spin(timeout: 0.1) { false }
    organizer.edit(task(2).id, [.setDue(TaskDue(date: day(3)))]); organizer.complete(task(3).id); organizer.createFromColumn(title: "Suelta", due: TaskDue(date: day(0)))
    var noted = CaptureTask(title: "Apuntada", destination: CaptureDestination(id: "todoist", label: "Todoist")); noted.priority = 1; organizer.createTask(noted)
    organizer.createTaskInBlock("block1", title: "Dentro", minutes: 25)
    _ = organizer.due(task(4), TaskDue(date: day(1))); _ = organizer.due(task(4), TaskDue(date: day(2)))
    let died = try story.moment(), kept = try Data(contentsOf: file())
    try story.revive(died); let shown = story.organizer.tasks.items.map(\.title)
    spin(timeout: 10) { quiet() }
    func whole() -> Bool {
        there("Otro nombre").count == 1 && there("Tarea 2").first?.due?.date == day(3) && there("Tarea 3").first?.completed == true && there("Suelta").count == 1
            && there("Dentro").count == 1 && story.organizer.state.blockTasks["block1"]?.map { story.organizer.tasks.item(id: $0.taskID)?.title } == ["Dentro"] && there("Apuntada").map(\.priority) == [1] && there("Tarea 4").first?.due?.date == day(2)
    }
    try check("kept: dead in the instant of the last gesture, all of them are there when it opens, and get to Todoist once (\(story.todoist.items.values.map { "\($0.title) \($0.due?.date ?? "-") \($0.completed) \($0.priority)" }.sorted()))",
              quiet() && whole() && ["Otro nombre", "Suelta", "Apuntada"].allSatisfy(shown.contains))
    try check("kept: with nothing on its way there is nothing kept", !FileManager.default.fileExists(atPath: file().path))

    // It died after the engine had taken them and before that was crossed out.
    let before = story.todoist.items; story.close(); try kept.write(to: file()); try story.open(); spin(timeout: 10) { quiet() }; spin(timeout: 0.2) { false }
    try check("kept: …and found again they are not made twice", story.todoist.items == before && !FileManager.default.fileExists(atPath: file().path))

    // «Deshacer» of one that has left and of one that has not, and dead right after.
    try begin("undone"); let other = story.organizer
    other.edit(task(1).id, [.setTitle("Otro nombre")]); spin(timeout: 0.1) { false }; other.edit(task(2).id, [.setDue(TaskDue(date: day(3)))]); spin(timeout: 0.1) { false }
    let was = task(2).due; story.app.shell.undoLast(); story.app.shell.undoLast()
    try story.revive(try story.moment()); spin(timeout: 10) { quiet() }; spin(timeout: 0.2) { false }
    try check("kept: undone and dead right after, they stay undone (\(story.organizer.tasks.units.map { "\($0.title) \($0.status)" }))", quiet() && there("Tarea 1").count == 1 && there("Otro nombre").isEmpty
        && there("Tarea 2").first?.due?.date == day(0) && was?.date == day(3) && story.organizer.tasks.item(id: task(1).id)?.title == "Tarea 1" && !FileManager.default.fileExists(atPath: file().path))

    // The same, once Todoist had it and only its answer was missing.
    try begin("arrived"); story.organizer.edit(task(1).id, [.setTitle("Otro nombre")]); spin(timeout: 0.1) { false }
    story.app.shell.undoLast(); let last = try story.moment(); story.todoist.edit("t1") { $0?.title = "Otro nombre" }
    try story.revive(last); spin(timeout: 10) { quiet() }; spin(timeout: 0.2) { false }
    try check("kept: …also what had got there, which is taken back", quiet() && there("Tarea 1").count == 1 && there("Otro nombre").isEmpty)

    // Refused once the app is open again: whoever was to take it out of its block went with the other one.
    try begin("refused"); story.organizer.createTaskInBlock("block1", title: "Dentro", minutes: 25)
    let inside = story.organizer.state.blockTasks["block1"]?.first.flatMap { story.organizer.tasks.item(id: $0.taskID)?.title }, gone = try story.moment()
    story.todoist.fate = { (false, .rejected(status: 403, message: "no")) }; try story.revive(gone); spin(timeout: 10) { quiet() }
    try story.run("releer") { await story.organizer.refresh() }
    try check("kept: a task of a block has its name from the first moment, and refused after opening again it leaves no row (\(inside ?? "-"))",
              inside == "Dentro" && story.organizer.state.blockTasks["block1"] == nil && there("Dentro").isEmpty && !story.organizer.tasks.items.contains { $0.title == "Dentro" })

    // «Deshacer» of one made in a block comes with it, not when its list answers.
    try begin("inside"); story.organizer.createTaskInBlock("block1", title: "Dentro", minutes: 25); spin(timeout: 0.1) { false }
    story.app.shell.undoLast(); let out = story.organizer.state.blockTasks["block1"] == nil && !story.organizer.tasks.items.contains { $0.title == "Dentro" }; try story.revive(try story.moment()); spin(timeout: 10) { quiet() }
    try check("kept: a task made in a block is undone at once, and does not come back", out && there("Dentro").isEmpty && story.organizer.state.blockTasks["block1"] == nil && !story.organizer.tasks.items.contains { $0.title == "Dentro" })

    // Changed in Todoist since, taking back its creation is not enough: it is deleted, and not given as gone while it is only hidden here.
    try begin("changed"); story.todoist.mute = false
    func round() throws { try story.run("los dos") { await story.phone.sync(); await story.pass(); await story.phone.sync() } }
    let own = try story.ask([.createTask(id: "propia", title: "Propia", due: nil)]); try round()
    let arrived = there("Propia").count == 1; if let id = there("Propia").first?.originID { story.todoist.edit(id) { $0?.priority = 2 } }
    try story.phone.undo(own.id); try round(); spin(timeout: 5) { quiet() }; try round()
    try check("kept: undone on the iPhone after a change in Todoist, it is not left there (\(there("Propia").count))", arrived && there("Propia").isEmpty && !story.organizer.tasks.items.contains { $0.title == "Propia" } && story.phone.pending.isEmpty)

    // Brought back without one of its subtasks: it is said, also when the undo ends late from the notch's bin, or the iPhone asked for it.
    func look() { story.app.shell.windowVisible = true; story.app.shell.applicationActive = true; story.organizer.render() }
    /// Todoist takes the task again and then not what hung from it.
    func family() throws { story.todoist.mute = false; story.todoist.edit("t3") { $0?.parentOriginID = "t1" }; try story.run("releer") { await story.organizer.refresh() } }
    func halfBack() { var back = 0; story.todoist.fate = { back += 1; return back == 1 ? nil : (false, .rejected(status: 400, message: "no")) } }
    let short = "«Tarea 1» ha vuelto sin una de sus subtareas: su lista no la ha aceptado."
    try begin("bin"); try family(); var undo: (() -> Void)?
    story.organizer.deleteFromNotch(task(1).id) { undo = $1 }; spin(timeout: 5) { undo != nil }; story.todoist.edit("t3") { $0 = nil }
    story.todoist.fate = { (false, .network("sin red")) }; undo?(); spin(timeout: 5) { story.organizer.tasks.units.last?.status == .undoing }
    let early = story.app.shell.notice; halfBack(); try story.run("releer") { await story.organizer.refresh() }; spin(timeout: 10) { quiet() }; look()
    try check("kept: undone late from the notch, what did not come back is said (\(story.app.shell.notice))", undo != nil && !early.contains("ha vuelto") && story.app.shell.notice == short && there("Tarea 1").count == 1 && there("Tarea 3").isEmpty)
    story.app.shell.notify(""); look(); let twice = story.app.shell.notice; story.close(); try story.open(); look()
    try check("kept: …once, also after opening again", twice.isEmpty && story.app.shell.notice.isEmpty)
    try begin("far"); try family(); try round(); let asked = task(1); try story.ask([.deleteTask(id: asked.id, title: asked.title, due: nil)]); try round(); story.todoist.edit("t3") { $0 = nil }
    halfBack(); let done = there("Tarea 1").isEmpty
    try story.ask([.createTask(id: asked.id, title: asked.title, due: nil)]); try round(); spin(timeout: 5) { quiet() }; let away = story.app.shell.notice; look()
    try check("kept: undone on the iPhone, it is said on the Mac when he is there (\(story.app.shell.notice))", done && away.isEmpty && story.app.shell.notice == short && there("Tarea 1").count == 1)

    // The tasks could not be read: what he has just written down is still there.
    try begin("unread"); story.organizer.edit(task(1).id, [.setTitle("Otro nombre")]); spin(timeout: 0.1) { false }; story.organizer.createTask(noted)
    let torn = try story.moment(); try Data("{".utf8).write(to: torn.appendingPathComponent("Organizer/tasks.json")); try story.revive(torn); spin(timeout: 10) { quiet() }
    try check("kept: with the tasks' own file damaged, a task just written down gets to Todoist all the same", there("Apuntada").map(\.priority) == [1] && story.organizer.tasks.items.count == 6)

    // A damaged one is set aside and the app opens all the same.
    story.close(); try Data("{".utf8).write(to: file()); try story.open(); let folder = try FileManager.default.contentsOfDirectory(atPath: file().deletingLastPathComponent().path)
    try check("kept: damaged, it is set aside", !FileManager.default.fileExists(atPath: file().path) && folder.contains { $0.hasPrefix("tasks-en-camino.ilegible") })
    // So are the blocks' own file and what waits for Google, and he is told: nothing else would.
    let quietly = !story.organizer.screen.detail.contains("Datos de los bloques") && !story.organizer.screen.detail.contains("Cambios para Google"); story.close()
    try Data("{".utf8).write(to: story.root.appendingPathComponent("Organizer/organizer-state.json")); try story.open(); story.organizer.render()
    try check("kept: with the blocks' file damaged it is said (\(story.organizer.screen.detail))", quietly && story.organizer.screen.detail.contains("Datos de los bloques"))
}

/// Nothing is lost in silence with the app closed in between: the day of a task goes where Google left its block, and what its list refused is said until read.
@MainActor func organizerLateChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var story = try MacStory(0, root.appendingPathComponent("start"), calm: true), ears: [TodoistDouble.Ear] = []
    defer { story.close(); ears.forEach { $0.shut = false } }
    let today = Calendar.current.startOfDay(for: story.now), busy: () -> (applied: Bool, status: Int)? = { (false, 503) }
    func hour(_ day: Int, _ h: Double) -> Date { Calendar.current.date(byAdding: .day, value: day, to: today)!.addingTimeInterval(h * 3600) }
    func day(_ n: Int) -> String { OrganizerFixture.day(story.now, n) }
    func begin(_ name: String) throws { story.close(); story = try MacStory(0, root.appendingPathComponent(name), calm: true); story.rough = false; ears.append(story.todoist.ear) }
    func there(_ title: String) -> [TaskItem] { story.todoist.items.values.filter { $0.title == title } }
    func start(_ id: String) -> Date? { (story.google.events[id]?["start"] as? [String: Any]).flatMap { $0["dateTime"] as? String }.flatMap(CalendarDates.parse) }
    func quiet() -> Bool { !story.organizer.refreshing && story.organizer.tasks.moving.isEmpty && story.organizer.tasks.orphans.isEmpty }
    func look() { story.app.shell.windowVisible = true; story.app.shell.applicationActive = true; story.organizer.render() }
    /// «Bloque 1» is of «Tarea 2», for today.
    func link() throws {
        let id = story.organizer.tasks.items.first { $0.originID == "t2" }!.id
        story.google.edit("block1") { $0["extendedProperties"] = ["private": ["deepworkURL": OrganizerPlan.blockURL(taskID: id)]] }
        story.runtime.calendar.syncNow(force: true); try story.wait("el bloque de la tarea") { story.organizer.render(); return OrganizerPlan.taskID(url: story.organizer.event("block1")?.url ?? "") == id }
    }

    for (name, fate, moves, block, task) in [("taken", { nil }, [1], hour(1, 13), 1), ("twice", { nil }, [1, 2], hour(2, 13), 2), ("refused", { (false, 400) }, [1], hour(0, 13), 0)] as [(String, () -> (applied: Bool, status: Int)?, [Int], Date, Int)] {
        try begin("day-\(name)"); try link(); story.google.fate = busy
        for to in moves { story.organizer.anchor = hour(to - 1, 12); story.organizer.render(); story.organizer.changeBlock("block1", start: hour(to, 13), end: hour(to, 15)) }
        let died = try story.moment(), before = there("Tarea 2").first?.due?.date
        story.google.fate = fate; try story.revive(died); spin(timeout: 10) { story.organizer.render(); return start("block1") == block && quiet() && there("Tarea 2").first?.due?.date == day(task) }; spin(timeout: 0.2) { false }
        try check("late: dead before Google answered, the task is where its block is (\(name): \(there("Tarea 2").first?.due?.date ?? "-"))", before == day(0) && start("block1") == block && there("Tarea 2").first?.due?.date == day(task) && quiet())
    }

    // Refused at once, with the window put away: it is said when he comes, with its name, and also if the app was closed before.
    try begin("hidden"); story.app.shell.windowVisible = false; story.organizer.refusalSeconds = 60; story.todoist.fate = { (false, .rejected(status: 403, message: "no")) }
    story.organizer.createFromColumn(title: "Suelta", due: nil); spin(timeout: 5) { quiet() && !story.organizer.tasks.refused.isEmpty }
    story.google.fate = { (false, 400) }; story.organizer.anchor = hour(0, 12); story.organizer.render(); story.organizer.changeBlock("block1", start: hour(0, 14), end: hour(0, 16))
    spin(timeout: 5) { !story.runtime.calendar.waits("block1") && !story.runtime.calendar.refusals.isEmpty }; story.app.shell.notify("")
    story.google.fate = { nil }; story.close(); try story.open(); story.organizer.refusalSeconds = 0.3; look()
    var heard: [String] = []; spin(timeout: 5) { let now = story.app.shell.notice; if !now.isEmpty, heard.last != now { heard.append(now) }; return heard.count > 1 && now.isEmpty }
    try check("late: refused with nobody looking, both are said when he comes (\(heard))", heard.contains { $0.hasPrefix("Google no movió «Bloque 1»") } && heard.contains { $0.hasPrefix("Todoist no creó «Suelta»") } && start("block1") == hour(0, 13))
    // The same with the app open all the time: he was in another one, and is back.
    try begin("elsewhere"); story.app.shell.windowVisible = true; story.app.shell.applicationActive = false; story.organizer.refusalSeconds = 0.3; story.google.fate = { (false, 400) }
    story.organizer.anchor = hour(0, 12); story.organizer.render(); story.organizer.changeBlock("block1", start: hour(0, 14), end: hour(0, 16))
    spin(timeout: 5) { !story.runtime.calendar.waits("block1") && !story.runtime.calendar.refusals.isEmpty }; story.organizer.render(); story.app.shell.notify(""); look()
    let back = spin(timeout: 5) { story.app.shell.notice.hasPrefix("Google no movió «Bloque 1»") }; spin(timeout: 5) { story.runtime.calendar.refusals.isEmpty }
    try check("late: refused while he was in another app, it is said when he is back", back && story.runtime.calendar.refusals.isEmpty)
    // In front of him it is said once, by whoever asked.
    try begin("seen"); look(); story.organizer.refusalSeconds = 0.3; story.google.fate = { (false, 400) }; story.organizer.anchor = hour(0, 12); story.organizer.render(); story.organizer.changeBlock("block1", start: hour(0, 14), end: hour(0, 16))
    let told = spin(timeout: 5) { story.app.shell.notice.contains("Google rechazó") }; spin(timeout: 0.3) { false }
    try check("late: refused in front of him, it is not kept for later (\(story.app.shell.notice))", told && story.runtime.calendar.refusals.isEmpty)

    // Moved again once open, with Google still silent: it is one trip.
    try begin("again"); try link(); story.google.fate = busy; story.organizer.changeBlock("block1", start: hour(1, 13), end: hour(1, 15)); try story.revive(try story.moment())
    story.organizer.anchor = hour(1, 12); story.organizer.render(); story.organizer.changeBlock("block1", start: hour(2, 13), end: hour(2, 15)); story.google.fate = { nil }
    spin(timeout: 10) { story.organizer.render(); return quiet() && there("Tarea 2").first?.due?.date == day(2) }
    try check("late: moved again after opening, the task ends where the block does (\(there("Tarea 2").first?.due?.date ?? "-"))", start("block1") == hour(2, 13) && there("Tarea 2").first?.due?.date == day(2) && quiet())

    // It died with a session running: it is told until when it counted, and «Seguir» goes on.
    try begin("cut"); try story.runtime.commands.start(objective: "Escribir"); try story.revive(try story.moment()); story.clock.now += 1_800_000; let before = story.app.shell.notice; look()
    let cut = story.app.shell.notice, held = story.runtime.sessions.snapshot(); story.app.shell.undoNotice()
    try check("late: a session cut short by the app dying is said, and goes on when he says (\(cut))", before.isEmpty && cut.contains("«Escribir» se quedó en pausa") && held.active?.phase == "paused" && held.elapsedMs < 60_000
        && story.runtime.sessions.snapshot().active?.phase == "running" && story.app.shell.notice.isEmpty)
    // Gone on and paused by him before the window is in front: nothing to say.
    try story.revive(try story.moment()); try story.runtime.commands.resume(); story.clock.now += 600_000; try story.runtime.commands.pause(); look()
    try check("late: …but not once it has gone on since", !story.app.shell.notice.contains("Escribir")); try story.runtime.commands.resume()
    try story.runtime.commands.pause(); let paused = try story.moment(); try story.revive(paused); look()
    try check("late: one he had paused himself says nothing", !story.app.shell.notice.contains("Escribir")); try story.runtime.commands.finish()

    // Done here with no network, and there too: it is as he asked, and nobody complains.
    try begin("both"); story.todoist.fate = { (false, .network("sin red")) }; story.organizer.complete(story.organizer.tasks.items.first { $0.originID == "t3" }!.id)
    spin(timeout: 5) { !story.organizer.tasks.moving.isEmpty && !story.organizer.tasks.stuck(for: 0) }
    story.todoist.edit("t3") { $0?.completed = true }; story.todoist.fate = { nil }; try story.run("releer") { await story.organizer.refresh() }; spin(timeout: 5) { quiet() }; look(); spin(timeout: 0.2) { false }
    try check("late: done in both places, nothing is said (\(story.app.shell.notice))", there("Tarea 3").first?.completed == true && story.organizer.tasks.refused.isEmpty && !story.app.shell.notice.contains("no guardó"))

    // Written down with its list silent, and refused once open again.
    try begin("silent"); story.todoist.mute = true
    var noted = CaptureTask(title: "Apuntada", destination: CaptureDestination(id: "todoist", label: "Todoist")); noted.priority = 1; story.organizer.createTask(noted)
    let gone = try story.moment(); story.todoist.fate = { (false, .rejected(status: 403, message: "no")) }; try story.revive(gone); story.organizer.refusalSeconds = 60
    spin(timeout: 10) { quiet() && !story.organizer.tasks.refused.isEmpty }; let unseen = story.app.shell.notice; look(); let said = story.app.shell.notice
    try check("late: a task its list refused after opening again is said when he is looking (\(said))", unseen.isEmpty && said.hasPrefix("Todoist no creó «Apuntada»: ") && there("Apuntada").isEmpty)
    story.close(); try story.open(); story.organizer.refusalSeconds = 60; look()
    try check("late: …and again if it was closed before it was read", story.app.shell.notice == said)
    story.todoist.fate = { nil }; story.app.shell.undoNotice(); spin(timeout: 10) { quiet() && there("Apuntada").count == 1 }
    try check("late: «Reintentar» makes it again, as it was", there("Apuntada").map(\.priority) == [1] && story.organizer.tasks.refused.isEmpty)
    story.close(); try story.open(); look(); try check("late: and it is not said twice", story.app.shell.notice.isEmpty)
}

/// What he writes in the block's editor outlives the app, and Google's «no».
@MainActor func organizerDraftChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var story = try MacStory(0, root.appendingPathComponent("start"), calm: true); defer { story.close() }
    let today = Calendar.current.startOfDay(for: story.now)
    func hour(_ h: Double) -> Date { today.addingTimeInterval(h * 3600) }
    func look() { story.app.shell.windowVisible = true; story.app.shell.applicationActive = true; story.organizer.render() }
    func begin(_ name: String) throws { story.close(); story = try MacStory(0, root.appendingPathComponent(name), calm: true); story.rough = false; story.organizer.anchor = hour(12); look()
        try story.wait("los bloques") { story.organizer.render(); return story.organizer.event("block1") != nil } }
    func editor() -> PlannerBlockEditor? { story.organizer.screen.blockEditor }
    func within(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + within($0) } }
    func write(title: String? = nil, notes: String? = nil) {
        guard let editor = editor() else { return }
        if let title, let field = within(editor).compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Título" }) { field.stringValue = title; editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field)) }
        if let notes, let text = within(editor).compactMap({ $0 as? NSTextView }).first(where: { $0.accessibilityLabel() == "Descripción" }) { text.string = notes; editor.textDidChange(Notification(name: NSText.didChangeNotification, object: text)) }
        spin(timeout: 0.05) { false }
    }
    func file() -> URL { story.root.appendingPathComponent("Organizer/editor.json") }
    func there() -> Bool { FileManager.default.fileExists(atPath: file().path) }
    func died() throws { try story.revive(try story.moment()); story.organizer.anchor = hour(12) }
    func named(_ title: String) -> [[String: Any]] { story.google.events.values.filter { $0["summary"] as? String == title } }

    // A new one, half written.
    try begin("new"); story.organizer.openEditor(story.organizer.newDraft(start: hour(18), end: hour(19), title: "")); spin(timeout: 0.05) { false }; let blank = there()
    write(title: "Preparar la charla", notes: "Tres ideas"); let kept = there()
    try died(); let hidden = editor() == nil; look()
    try check("draft: dead with a new block half written, it is there when he comes back", !blank && kept && hidden && editor()?.written.title == "Preparar la charla" && editor()?.written.notes == "Tres ideas" && editor()?.written.start == hour(18))
    write(notes: "Tres ideas y un final"); try died(); look()
    try check("draft: …with what he added after it", editor()?.written.notes == "Tres ideas y un final")
    editor().map { $0.onSave($0.written) }; spin(timeout: 5) { named("Preparar la charla").count == 1 }
    try check("draft: saved, it is in Google once and nothing is left", named("Preparar la charla").count == 1 && !there() && editor() == nil)
    try died(); look(); try check("draft: …and it does not open again", editor() == nil)

    // One there was: only what he changed is his.
    try begin("old"); story.organizer.editBlock("block1"); write(notes: "Llevar el informe"); try died(); story.google.edit("block1") { $0["summary"] = "Cambiado fuera" }
    story.runtime.calendar.syncNow(force: true); try story.wait("el nombre") { story.organizer.render(); return story.organizer.event("block1")?.title == "Cambiado fuera" }; look()
    editor().map { $0.onSave($0.written) }; spin(timeout: 5) { story.google.events["block1"]?["description"] as? String == "Llevar el informe" }
    try check("draft: of a block there was, it goes over what was changed elsewhere", story.google.events["block1"]?["description"] as? String == "Llevar el informe" && story.google.events["block1"]?["summary"] as? String == "Cambiado fuera")
    // Left by him, it is gone; and another block is not opened over one half written.
    try begin("left"); story.organizer.editBlock("block1"); write(notes: "Nada"); editor()?.onCancel(); let left = !there()
    story.organizer.editBlock("block1"); write(notes: "A medias"); try story.revive(try story.moment()); story.organizer.anchor = hour(12)
    try story.wait("los bloques") { story.organizer.render(); return story.organizer.event("block2") != nil }; story.organizer.editBlock("block2")
    try check("draft: cancelled, it goes; and opening another block does not write over it", left && editor()?.draft.id == "block1" && editor()?.written.notes == "A medias")
    editor()?.onCancel()
    story.close(); try Data("{".utf8).write(to: file()); try story.open(); look()
    let folder = try FileManager.default.contentsOfDirectory(atPath: file().deletingLastPathComponent().path)
    try check("draft: damaged, it is set aside and the app opens", editor() == nil && !there() && folder.contains { $0.hasPrefix("editor-ilegible") })

    // Google says no in front of him: it waits as long as it takes, also with the app closed in between.
    try begin("refused"); story.organizer.refusalSeconds = 0.3; story.google.fate = { (false, 400) }
    story.organizer.openEditor(story.organizer.newDraft(start: hour(18), end: hour(19), title: "")); write(title: "Preparar la charla", notes: "Tres ideas"); editor().map { $0.onSave($0.written) }
    let said = spin(timeout: 5) { story.app.shell.notice.hasPrefix("Google no creó «Preparar la charla»") }; spin(timeout: 5) { story.app.shell.notice.isEmpty }; spin(timeout: 0.5) { false }
    let quiet = story.app.shell.notice.isEmpty
    story.google.fate = { nil }; try died(); story.organizer.refusalSeconds = 60; look(); spin(timeout: 15) { !story.app.shell.notice.isEmpty }; let again = story.app.shell.notice; story.app.shell.undoNotice()
    try check("draft: refused, it is said, and what he wrote waits for him also after closing (\(again))", said && quiet && again.hasPrefix("Google no creó «Preparar la charla»") && editor()?.written.notes == "Tres ideas" && there() && story.runtime.calendar.refusals.isEmpty)
    editor().map { $0.onSave($0.written) }; spin(timeout: 5) { named("Preparar la charla").count == 1 }
    try check("draft: …and saved again it gets there", named("Preparar la charla").first?["description"] as? String == "Tres ideas" && !there())
    // The same with a change.
    try begin("changed"); story.organizer.refusalSeconds = 60; story.google.fate = { (false, 400) }; story.organizer.editBlock("block1"); write(notes: "Llevar el informe"); editor().map { $0.onSave($0.written) }
    let no = spin(timeout: 5) { story.app.shell.notice.hasPrefix("Google no cambió «Bloque 1»") }; story.google.fate = { nil }; story.app.shell.undoNotice(); let back = editor()?.written.notes
    editor().map { $0.onSave($0.written) }; spin(timeout: 5) { story.google.events["block1"]?["description"] as? String == "Llevar el informe" }
    try check("draft: a change Google refused comes back with what he wrote", no && back == "Llevar el informe" && story.google.events["block1"]?["description"] as? String == "Llevar el informe" && !there())

    // A new one with guests, place and colour, that the editor does not show: made again it has them, also with the app closed while it was open. Nobody is written to without his yes.
    try begin("dressed"); story.organizer.refusalSeconds = 60; story.google.fate = { (false, 400) }
    var dressed = CalendarEvent(calendarID: "work", title: "Comida", start: CalendarDates.text(hour(18)), end: CalendarDates.text(hour(19)))
    dressed.location = "Aula 2"; dressed.colorID = "6"; dressed.attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")]; dressed.tellsGuests = true
    story.organizer.createNow(dressed, kind: "deep", notice: "Creado."); spin(timeout: 5) { story.app.shell.notice.hasPrefix("Google no creó «Comida»") }; story.google.fate = { nil }
    story.app.shell.undoNotice(); write(notes: "Llevar el informe"); let offered = editor() != nil; try died(); look()
    editor().map { $0.onSave($0.written) }; spin(timeout: 0.3) { false }
    let question = story.organizer.screen.planner.scopeDialog, silent = named("Comida").isEmpty && editor() != nil; question?.answer(.alertFirstButtonReturn); spin(timeout: 5) { !named("Comida").isEmpty }
    let made = named("Comida").first
    try check("draft: a new one refused with guests, place and colour is made again with them, once he says yes (\(made ?? [:]))", offered && question != nil && silent && named("Comida").count == 1 && made?["location"] as? String == "Aula 2" && made?["colorId"] as? String == "6"
        && (made?["attendees"] as? [[String: Any]])?.compactMap { $0["email"] as? String } == ["ana@example.com"] && made?["description"] as? String == "Llevar el informe" && editor() == nil && !there())

    // One for Todoist does not become Google's by being opened again.
    try begin("todoist"); var plan = story.organizer.newDraft(start: hour(18), end: hour(19), title: ""); plan.destination = "todoist"; story.organizer.openEditor(plan); write(title: "Comprar pan"); try died(); look()
    let place = editor()?.written.destination; editor().map { $0.onSave($0.written) }; spin(timeout: 5) { story.todoist.items.values.contains { $0.title == "Comprar pan" } }
    try check("draft: one for Todoist is still for Todoist", place == "todoist" && story.todoist.items.values.filter { $0.title == "Comprar pan" }.count == 1 && named("Comprar pan").isEmpty && !there())
    // Two changes in a row, and no to both: neither is lost.
    try begin("both"); story.organizer.refusalSeconds = 60; story.google.fate = { (false, 503) }
    story.organizer.editBlock("block1"); write(notes: "Llevar el informe"); editor().map { $0.onSave($0.written) }; spin(timeout: 0.3) { false }
    story.organizer.editBlock("block1"); write(title: "Con otro nombre"); editor().map { $0.onSave($0.written) }; story.google.fate = { (false, 400) }
    spin(timeout: 10) { !story.runtime.calendar.waits("block1") }; story.google.fate = { nil }
    for _ in 0..<2 where !story.runtime.calendar.refusals.isEmpty { story.organizer.tellingRefusal = false; story.app.shell.notify(""); story.organizer.render(); story.app.shell.undoNotice(); editor().map { $0.onSave($0.written) }; spin(timeout: 5) { !story.runtime.calendar.waits("block1") } }
    try check("draft: two changes refused in a row, both can be saved again", story.google.events["block1"]?["description"] as? String == "Llevar el informe" && story.google.events["block1"]?["summary"] as? String == "Con otro nombre" && story.runtime.calendar.refusals.isEmpty)
    // Done again by hand, it is not said any more.
    try begin("by hand"); story.organizer.refusalSeconds = 0.3; story.google.fate = { (false, 400) }; story.organizer.editBlock("block1"); write(notes: "Llevar el informe"); editor().map { $0.onSave($0.written) }
    spin(timeout: 5) { !story.runtime.calendar.refusals.isEmpty }; let waits = !story.runtime.calendar.refusals.isEmpty; story.google.fate = { nil }; spin(timeout: 5) { story.app.shell.notice.isEmpty }
    story.organizer.editBlock("block1"); write(notes: "Llevar el informe"); editor().map { $0.onSave($0.written) }; spin(timeout: 5) { story.google.events["block1"]?["description"] as? String == "Llevar el informe" }; try died(); look(); spin(timeout: 0.3) { false }
    try check("draft: written again by hand, it is not said again (\(story.app.shell.notice))", waits && story.runtime.calendar.refusals.isEmpty && !story.app.shell.notice.contains("Bloque 1"))
    // Saved in the instant it died: it is not offered as if it had not been.
    try begin("instant"); story.organizer.openEditor(story.organizer.newDraft(start: hour(18), end: hour(19), title: "")); write(title: "Preparar la charla"); let paper = try Data(contentsOf: file())
    editor().map { $0.onSave($0.written) }; spin(timeout: 5) { named("Preparar la charla").count == 1 }; story.close(); try paper.write(to: file()); try story.open(); story.organizer.anchor = hour(12)
    try story.wait("el bloque") { story.organizer.render(); return !story.organizer.read(DateInterval(start: today, duration: 86400)).events.filter { $0.title == "Preparar la charla" }.isEmpty }; look()
    try check("draft: saved in the instant it died, it is not opened again", editor() == nil && !there())
}

/// What the app does not read of an event (its room, attachments, other reminders, visibility, the call of another company) is
/// Google's: no gesture on the Mac takes it away.
@MainActor func organizerRoomChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let story = try MacStory(0, root, calm: true); defer { story.close() }
    story.rough = false
    let organizer = story.organizer, google = story.google, id = "block1", shell = story.app.shell!
    let room: [String: Any] = ["email": "sala@resource.calendar.google.com", "displayName": "Sala 2", "resource": true, "responseStatus": "accepted"]
    let unread: [String: Any] = ["attendees": [["email": "ana@example.com", "displayName": "Ana", "responseStatus": "accepted", "comment": "Llego tarde"], room],
        "attachments": [["fileUrl": "https://example.com/acta", "title": "Acta"]], "visibility": "private", "transparency": "transparent",
        "reminders": ["useDefault": false, "overrides": [["method": "email", "minutes": 60], ["method": "popup", "minutes": 10]]],
        "conferenceData": ["conferenceId": "z", "entryPoints": [["entryPointType": "phone", "uri": "tel:+34000000000"]]]]
    google.edit(id) { $0.merge(unread) { $1 } }
    google.edit("block2") { $0["attendees"] = [room] }
    // Asked again if a reading was already on its way when it changed.
    func again(_ what: String, _ done: @escaping () -> Bool) throws {
        for _ in 0..<20 { story.runtime.calendar.syncNow(force: true); if spin(timeout: 0.5, until: { organizer.render(); return done() }) { return } }
        try need(false, "no se relee: \(what) \(organizer.event("block0").map { "\($0.start) \($0.end)" } ?? "sin bloque 0") · Google \(google.events["block0"]?["start"] ?? "-")")
    }
    try again("la sala") { organizer.event(id)?.hasRoom == true && organizer.event("block2")?.hasRoom == true }
    func now(_ key: String) -> Date? { ((google.events[id]?[key] as? [String: Any])?["dateTime"] as? String).flatMap(CalendarDates.parse) }
    func title() -> String { google.events[id]?["summary"] as? String ?? "" }
    func kept() -> Bool { NSDictionary(dictionary: google.events[id]!.filter { unread[$0.key] != nil }).isEqual(to: unread) }
    // Ana is told of the hour and the name: he is asked first (`asked`), and says yes. Of the rest, nothing is asked.
    func yes(_ what: String, _ asked: Bool = true) throws {
        let question = organizer.screen.planner.scopeDialog
        try need((question != nil) == asked, "\(what): \(question.map { "pregunta «\($0.heading)»" } ?? "no pregunta")"); question?.answer(.alertFirstButtonReturn)
    }
    func answered(_ what: String, asked: Bool = false, _ done: @escaping () -> Bool) throws { try yes(what, asked); try story.wait(what) { done() && !organizer.blockWrites.values.contains { $0.status == .pending } } }
    let start = now("start")!, end = now("end")!, hour = 3600.0

    organizer.changeBlock(id, start: start + hour, end: end + hour)
    try answered("mover", asked: true) { now("start") == start + hour }
    try check("Moving an event keeps its room and all that the app does not read", kept())
    organizer.changeBlock(id, start: start + hour, end: end + 1.5 * hour)
    try answered("estirar", asked: true) { now("end") == end + 1.5 * hour }
    try check("…so does stretching it", kept())
    var draft = organizer.draft(organizer.event(id)!)!; draft.title = "Otro nombre"; organizer.saveDraft(draft)
    try answered("renombrar", asked: true) { title() == "Otro nombre" }
    try check("…and renaming it", kept())
    organizer.recolorBlock(id, "9")
    try answered("color") { google.events[id]?["colorId"] as? String == "9" }
    try check("…and its colour", kept())
    for (what, asked, done) in [("deshacer color", false, { google.events[id]?["colorId"] == nil }), ("deshacer nombre", true, { title() == "Bloque 1" }), ("deshacer estirar", true, { now("end") == end + hour }), ("deshacer mover", true, { now("start") == start && now("end") == end })] as [(String, Bool, () -> Bool)] {
        shell.undoLast(); try answered(what, asked: asked, done)
        try check("Undoing keeps them too: \(what)", kept())
    }
    // The reminder the app shows changes; the email one, that it does not, stays.
    var sooner = organizer.draft(organizer.event(id)!)!; sooner.reminderMinutes = 5; organizer.saveDraft(sooner)
    func reminders() -> [String] { ((google.events[id]?["reminders"] as? [String: Any])?["overrides"] as? [[String: Any]] ?? []).map { "\($0["method"]!) \($0["minutes"]!)" }.sorted() }
    try answered("aviso") { reminders().contains("popup 5") }
    try check("Changing the reminder keeps the ones the app does not show (\(reminders()))", reminders() == ["email 60", "popup 5"])
    shell.undoLast(); try answered("deshacer aviso") { reminders().contains("popup 10") }
    try check("…also undoing it", reminders() == ["email 60", "popup 10"])
    google.edit(id) { $0["reminders"] = unread["reminders"] }
    try again("avisos") { organizer.event(id)?.reminderMinutes == 10 }
    // «Reajustar» of a block that landed on it: it is the other that leaves.
    google.edit("block0") { $0["start"] = ["dateTime": CalendarDates.text(start - hour / 2)]; $0["end"] = ["dateTime": CalendarDates.text(start + hour)] }
    try again("choque") { organizer.event("block0").flatMap { CalendarDates.parse($0.start) } == start - hour / 2 }
    organizer.screen.planner.onReadjust("block0")
    try answered("reajustar") { ((google.events["block0"]?["start"] as? [String: Any])?["dateTime"] as? String).flatMap(CalendarDates.parse) != start - hour / 2 }
    try check("«Reajustar» leaves it where it is, whole", kept() && now("start") == start)
    try check("A room without guests also stays put", organizer.event("block2")?.hasOtherAttendees == false && organizer.screen.planner.state.items.first { $0.id == "block2" }?.guests == true)
    // A room that said no is not booked.
    google.edit("block3") { var no = room; no["responseStatus"] = "declined"; $0["attendees"] = [no]; $0["summary"] = "Sin sala al final" }
    try again("sala que no") { organizer.event("block3")?.title == "Sin sala al final" }
    try check("A room that declined does not hold the block", organizer.event("block3")?.hasRoom == false)
    // A name refused by Google does not slip in with the hour changed behind it.
    let left = DispatchSemaphore(value: 0), gate = DispatchSemaphore(value: 0); var refused = false
    google.fate = { guard !refused else { return nil }; refused = true; left.signal(); gate.wait(); return (false, 400) }
    let from = now("start")!, to = now("end")!
    var renamed = organizer.draft(organizer.event(id)!)!; renamed.title = "Rechazado"; organizer.saveDraft(renamed); try yes("rechazado")
    let sent = left.wait(timeout: .now() + 5) == .success
    organizer.changeBlock(id, start: from + hour / 2, end: to + hour / 2); try yes("la hora tras un rechazo"); gate.signal()
    try answered("la hora tras un rechazo") { now("start") == from + hour / 2 }
    try check("A refused name does not go with the next change", sent && title() == "Bloque 1" && kept())
    // Worked on, a block with a room keeps its hours: the time goes apart.
    func hours(_ id: String) -> [String?] { ["start", "end"].map { (google.events[id]?[$0] as? [String: Any])?["dateTime"] as? String } }
    let booked = hours("block2"); story.clock.now = CalendarDates.parse(booked[0]!)!.addingTimeInterval(600).timeIntervalSince1970 * 1000
    organizer.render(); organizer.startBlock("block2"); let working = organizer.openSession != nil
    story.clock.now += 20 * 60_000; organizer.finishOpen()
    try answered("anotar lo trabajado") { google.live.contains { ($0["summary"] as? String)?.hasPrefix("Deep work") == true && ($0["description"] as? String)?.contains("Minutos efectivos") == true } }
    try check("A session in a block with a room leaves its hours and its room", working && hours("block2") == booked && (google.events["block2"]?["attendees"] as? [Any])?.count == 1)
    // Deleted and brought back it is another event: the room is gone and it is said.
    organizer.deleteBlock(id); try answered("borrar", asked: true) { google.events[id]?["status"] as? String == "cancelled" }
    shell.undoLast()
    try answered("volver", asked: true) { google.live.contains { $0["summary"] as? String == "Bloque 1" } }
    try check("A deleted event that comes back says its room did not (\(shell.view.notice.stringValue))", shell.view.notice.stringValue == "«Bloque 1» ha vuelto sin su sala: resérvala otra vez en Google Calendar.")
}
