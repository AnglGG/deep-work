import Foundation

/// The real organizer, seen by the sync. Everything runs on the main actor.
@MainActor public protocol SyncHost: AnyObject {
    /// nil: ready. Otherwise why orders must wait a moment («Conectando con Google…»); they stay in the inbox.
    var unready: String? { get }
    /// Why these changes must wait, when it is only about them («Leyendo ese día de Google»).
    func unready(for ops: [SyncOp]) -> String?
    /// What the phone should show now. It must already include every change `perform` answered `.done` for.
    func picture() -> SyncPicture
    /// The task as it is now, done or not, wherever it is; nil when it does not exist.
    func task(_ id: String) -> SyncTask?
    /// Whether it is still nobody's, to be taken.
    func free(_ id: String) -> Bool
    /// Done or reopened here and its origin still to answer: it is seen as asked, and that is not yet done.
    func moving(_ task: String) -> Bool
    /// The days of `span` as they are now, also outside the photo: what a `SyncReading` is compared with.
    func picture(of span: SyncSpan) -> SyncPicture
    /// The block as it is now, also outside the days of the photo; `near`: where the client saw it.
    func block(_ id: String, near: Date?) -> SyncBlock?
    func work() -> SyncWork?
    /// Makes one change through the organizer's usual path. It can be called again for a change already made (the app died
    /// before writing it down) and must then leave a single result: creations use the id given, work is recorded by its hours.
    /// It need not wait for Google: `finish` does, once for the whole order.
    func perform(_ step: SyncStep) async -> SyncResult
    /// The Mac took the block out of `span` by itself, because the work before it went on: nobody chose where it is now.
    func aside(_ id: String, from span: SyncSpan) -> Bool
    /// Of one day, by the Mac's calendar.
    func sameDay(_ one: Date, _ other: Date) -> Bool
    /// The timer alone was made longer, so the block already reads as this asks: the minutes are still to be taken back.
    func lent(_ id: String, from: SyncSpan, to: SyncSpan) -> Bool
    /// Somebody else is in the block under way: its hours are not changed from the phone, only its timer.
    func keeps(_ id: String) -> Bool
    /// Why a task done from here cannot be opened again, when it cannot: one that repeats has gone to its next date.
    func stays(_ task: String) -> String?
    /// What that step wrote is still here, on its way: undoing it takes it back before it leaves, whatever is seen meanwhile.
    func waits(_ step: String) -> Bool
    /// Takes it back before it leaves. nil: it had left already, or was never written.
    func withdraw(_ step: String) async -> SyncResult?
    /// After the last change of an order: `.refused` if any was refused in the end. A refusal that comes later is told with `refuse`.
    func finish(_ order: String) async -> SyncResult
    /// Something of it was asked for, was given as `.later` and is still being done: why it waits. Until then it is not asked again.
    func sending(_ order: String) -> String?
    /// The lists already have what that step asked for. Whatever has been done with it since is Ángel's: it is not asked again, nor is it a conflict.
    /// `detail`: with what goes in a change of its own.
    func has(_ step: String, detail: Bool) -> Bool
}
extension SyncHost {
    public func unready(for ops: [SyncOp]) -> String? { nil }
    public func picture(of span: SyncSpan) -> SyncPicture { picture() }
    public func moving(_ task: String) -> Bool { false }
    public func free(_ id: String) -> Bool { false }
    public func stays(_ task: String) -> String? { nil }
    public func sameDay(_ one: Date, _ other: Date) -> Bool { Calendar.current.isDate(one, inSameDayAs: other) }
    public func lent(_ id: String, from: SyncSpan, to: SyncSpan) -> Bool { false }
    public func aside(_ id: String, from span: SyncSpan) -> Bool { false }
    public func keeps(_ id: String) -> Bool { false }
    public func waits(_ step: String) -> Bool { false }
    public func withdraw(_ step: String) async -> SyncResult? { nil }
    public func finish(_ order: String) async -> SyncResult { .done }
    public func sending(_ order: String) -> String? { nil }
    public func has(_ step: String, detail: Bool) -> Bool { false }
}

public struct SyncStep: Sendable {
    public var op: SyncOp
    /// Unique and always the same for this change: the name for whatever it writes.
    public var id: String
    /// The id of the step it undoes, when it does.
    public var undoes: String?
    /// The session this starts had already ended when the order arrived: its end comes next and says its hours.
    public var ended: Bool
    /// When the stretch this starts stopped, also by a pause, if that had already happened when the order arrived.
    public var until: Date?
    /// Its order brings changes of something else, that refusing this one would take back too. Not with hours it takes away first: refused, those stay.
    public var others = false
    /// Asked by the Mac itself (a thread, through the app), and not by a phone.
    public var ours = false
    /// The same order goes on with the session of this block.
    public var resumes = false
    /// The same order pauses the session of this block, and none goes on with it.
    public var pauses = false
    /// The order it belongs to.
    public var order: String { String(id.prefix { $0 != "/" }) }
}

public enum SyncResult: Equatable, Sendable {
    case done
    case conflict(String), refused(String)
    /// Cannot be done right now: it stays in the inbox and is tried on the next sync.
    case later(String)
    var outcome: SyncOutcome {
        switch self { case .done: .done; case let .conflict(text): .conflict(text); case let .refused(text), let .later(text): .refused(text) }
    }
}

/// The Mac's end: takes orders from the transport, applies each once, and publishes the photo with their answers.
@MainActor public final class SyncDesk {
    struct Entry: Codable, Equatable {
        var outcome: SyncOutcome, device: String, title: String
        /// The transport it came by.
        var via: String
        var at: Date
        /// Its record is still in transit, so the photo keeps answering it.
        var open = true
        var lateUntil: Date?
        /// Kept a day, to take the rest back if part of it is refused late.
        var parcel: SyncParcel?
        /// The changes it made itself: what it found done is not its own to take back.
        var made: [Int]?
        /// Its changes regretted before they left, which it neither made nor takes back.
        var dropped: [Int]?
        /// Of the Mac itself, refused after its answer: Ángel has not read it yet.
        var unheard: Bool?
    }
    struct Waiting: Codable, Equatable {
        var parcel: SyncParcel, header: SyncOrderHeader, via: String
        /// The changes that were about to be made or are: after a cut or a wait, what is found made is its own.
        var steps: [Int] = []
        /// It had been given as done.
        var late: Bool?
        /// Asked for in the Mac itself: refused after its answer, that is told too.
        var told: Bool?
        /// It was refused half-way, so it only goes back from here, also after a cut.
        var back: SyncOutcome?
        /// Its changes regretted while it waited: as if it had never asked for them.
        var dropped: [Int]?
    }
    struct Log: Codable {
        var version = SyncVersion.current
        /// When this log was created: photos of an older log lose to this one's.
        var created: Int
        var number = 0
        /// By transport: where its next read starts.
        var tokens: [String: Data] = [:]
        var inbox: [Waiting] = []
        /// The order being applied: if the app dies, it is applied again knowing it may be half done.
        var applying: String?
        var entries: [String: Entry] = [:]
        /// Per phone: every order up to this number has arrived.
        var arrived: [String: Int] = [:]
    }
    public enum Failure: Error { case newerLog }

    public private(set) var problem: SyncTransportError?
    /// Orders held and why, by id.
    public private(set) var waiting: [String: String] = [:]
    public var inboxCount: Int { log.inbox.count }
    /// After an order given as done was refused and taken back: its id and why.
    public var onLate: (String, String) -> Void = { _, _ in }

    private let transports: [String: SyncTransport], store: SyncStore, now: () -> Date
    private weak var owner: SyncHost?
    /// Only inside a pass, which keeps it alive to its end.
    private var host: SyncHost { owner! }
    private var log: Log
    private var published: (picture: SyncPicture, waiting: [String: String])?
    /// Transports whose photo is not the last one.
    private var behind: Set<String>
    /// A pass is under way: whoever asks for one now joins it and does not wait for it.
    public private(set) var syncing = false
    private var again = false, applying = false
    /// Orders of the Mac whose answer has not been given yet: it says by itself that they were refused.
    private var answering: Set<String> = []
    /// How long an answered order is remembered once its record is gone, and how long a photo keeps answering a lost phone.
    static let memory: TimeInterval = 30 * 86400, lateMemory: TimeInterval = 7 * 86400
    /// The Mac did not know orders this new.
    static let updateText = "Actualiza Deep Work en el Mac"

    /// `transports`: one per way in («icloud» for the iPhone, «local» for Claude), under names that must not change. The
    /// photo goes to all of them; one that fails does not hold the others. Throws when the log is there but cannot be read: starting an empty one would apply old orders again.
    public init(transports: [String: SyncTransport], store: SyncStore, host: SyncHost, now: @escaping () -> Date = Date.init) throws {
        self.transports = transports; behind = Set(transports.keys); self.store = store; owner = host; self.now = now
        if let data = try store.load() {
            struct Version: Decodable { var version: Int }
            guard try SyncCoding.decode(Version.self, data).version <= SyncVersion.current else { throw Failure.newerLog }
            log = try SyncCoding.decode(Log.self, data)
        } else { log = Log(created: SyncSpan.second(now())); try save() }
    }

    /// One pass: read orders, apply them, publish. Calls while one runs join into one more pass. True when all of it worked.
    @discardableResult public func sync() async -> Bool {
        guard let alive = owner else { return false }
        defer { withExtendedLifetime(alive) {} }
        if syncing { again = true; return problem == nil }
        syncing = true; defer { syncing = false }
        var worked = true
        repeat {
            again = false; worked = true; problem = nil
            for name in transports.keys.sorted() { do { try await receive(name) } catch { fail(error); worked = false } }
            // What already arrived is applied, and the photo tried, whatever happened with the reading.
            do { try await applyInbox() } catch { fail(error); worked = false }
            do { if try await !publish() { worked = false } } catch { fail(error); worked = false }
        } while again && worked
        return worked
    }

    /// An order from the Mac itself (Claude's local server asks through the app): the same queue, checks and memory as any
    /// other. The same `id` again is the same order. nil and a text: it waits, and goes on by itself.
    public func submit(_ ops: [SyncOp], id: String, reading: [SyncReading] = [], undoes: String? = nil, title: String? = nil) async throws -> (outcome: SyncOutcome?, waiting: String?) {
        if log.entries[id] == nil, !log.inbox.contains(where: { $0.parcel.id == id }) {
            let device = "mac", last = log.inbox.filter { $0.header.device == device }.map(\.header.number).max() ?? 0
            let order = SyncOrder(id: id, device: device, number: max(last, log.arrived[device] ?? 0) + 1, at: now(), ops: ops, reading: reading, undoes: undoes, title: title)
            let parcel = try SyncParcel(order), header = try SyncCoding.decode(SyncOrderHeader.self, parcel.data)
            log.inbox.append(Waiting(parcel: parcel, header: header, via: "", told: true))
            do { try save() } catch { log.inbox.removeAll { $0.parcel.id == id }; throw error }
        }
        guard let alive = owner else { return (nil, "Deep Work se está cerrando") }
        defer { withExtendedLifetime(alive) {} }
        answering.insert(id); defer { answering.remove(id) }
        try await applyInbox()
        // The photo goes out by its own; the answer does not wait for iCloud.
        if !transports.isEmpty { Task { await sync() } }
        return (log.entries[id]?.outcome, waiting[id])
    }

    /// What an order that still waits is about.
    public func name(_ order: String) -> String? { log.inbox.first { $0.parcel.id == order }?.header.title }
    /// What an order of the Mac itself that still waits asks for. nil: it does not wait, or it is being taken back.
    public func asked(_ order: String) -> [SyncOp]? { log.inbox.first { $0.parcel.id == order }.flatMap(asked) }
    private func asked(_ item: Waiting) -> [SyncOp]? {
        guard item.header.device == "mac", item.back == nil, let order = try? SyncCoding.decode(SyncOrder.self, item.parcel.data) else { return nil }
        return order.ops.indices.filter { item.dropped?.contains($0) != true }.map { order.ops[$0] }
    }
    /// The orders of the Mac itself that wait and ask for `op`.
    public func asking(for op: SyncOp) -> [String] { log.inbox.filter { asked($0)?.contains(op) == true }.map(\.parcel.id) }
    /// Ángel no longer wants `op`, of an order that waits: only that is taken out of it, before it leaves, and the rest goes on. False: it had been
    /// done already, and undoing it is a change of its own.
    public func drop(_ op: SyncOp, of order: String) async throws -> Bool {
        guard let alive = owner else { return false }
        defer { withExtendedLifetime(alive) {} }
        while applying { try? await Task.sleep(nanoseconds: 5_000_000) }
        applying = true; defer { applying = false }
        // Still being done: whoever regrets it asks for the opposite, that comes after.
        guard host.sending(order) == nil, let item = log.inbox.first(where: { $0.parcel.id == order }), asked(item)?.contains(op) == true,
              let content = try? SyncCoding.decode(SyncOrder.self, item.parcel.data), let index = content.ops.firstIndex(of: op) else { return false }
        let step = order + "/\(index)"
        if host.waits(step) { guard await host.withdraw(step) != nil, host.sending(order) == nil else { return false } } else if item.steps.contains(index) { return false }
        guard let place = log.inbox.firstIndex(where: { $0.parcel.id == order }) else { return true }
        log.inbox[place].dropped = (log.inbox[place].dropped ?? []) + [index]; log.inbox[place].steps.removeAll { $0 == index }
        if log.inbox[place].dropped!.count == content.ops.count { try settle(log.inbox[place], .done) } else { try save() }
        return true
    }
    /// An order of the Mac itself given as done.
    public func stands(_ order: String) -> Bool { log.entries[order].map { $0.device == "mac" && $0.outcome == .done } ?? false }
    /// What an order of the Mac itself, already answered, was about. nil: it came from a phone, which hears of it by itself.
    public func title(_ order: String) -> String? { log.entries[order].flatMap { $0.device == "mac" ? $0.title : nil } }

    /// The last order whose id begins with `prefix`, made since `date` or still `waiting`. nil: none, refused, or undone by one whose id is
    /// its own and «-u…». It is read from the log, so it is remembered after closing the app.
    public func last(_ prefix: String, since date: Date) -> (id: String, at: Date, waiting: Bool)? {
        func undone(_ id: String) -> Bool {
            log.entries.contains { $0.key.hasPrefix(id + "-u") && $0.value.outcome == .done } || log.inbox.contains { $0.parcel.id.hasPrefix(id + "-u") }
        }
        func own(_ id: String) -> Bool { id.hasPrefix(prefix) && !id.contains("-u") && !undone(id) }
        if let held = log.inbox.last(where: { own($0.parcel.id) }) { return (held.parcel.id, now(), true) }
        return log.entries.filter { $0.value.outcome == .done && $0.value.at >= date && own($0.key) }.max { $0.value.at < $1.value.at }.map { ($0.key, $0.value.at, false) }
    }

    /// Google or Todoist refused, minutes or days later, something already answered as done: the rest of its order goes
    /// back too, on the next pass, and its client is told. `back`: what was refused is one of its changes going back.
    /// False: nobody here remembers that order, so whoever refuses it has to say it.
    @discardableResult public func refuse(_ order: String, reason: String, back: Bool = false) throws -> Bool {
        if let place = log.inbox.firstIndex(where: { $0.parcel.id == order }) {
            // Not answered yet: it is refused, and all of it goes back on the next pass. Going back already, that pass finds what is left to do.
            if log.inbox[place].back == nil { log.inbox[place].back = .refused(reason); try save() }
            return true
        }
        guard let entry = log.entries[order] else { return false }
        // Refused before (its task in Todoist, now its block in Google): it was told then. Not that something of it stayed.
        guard back ? entry.outcome.reason?.contains(Self.half) != true : entry.outcome == .done else { return true }
        let reason = back ? Self.halfDone(entry.outcome.reason ?? reason) : reason
        if !back, let parcel = entry.parcel, let header = try? SyncCoding.decode(SyncOrderHeader.self, parcel.data), let content = try? SyncCoding.decode(SyncOrder.self, parcel.data) {
            log.entries[order] = nil
            log.inbox.append(Waiting(parcel: parcel, header: header, via: entry.via, steps: (entry.made ?? Array(content.ops.indices)).filter { content.ops.indices.contains($0) && entry.dropped?.contains($0) != true }, late: true, back: .refused(reason), dropped: entry.dropped))
        } else {
            log.entries[order]!.outcome = .refused(reason); log.entries[order]!.lateUntil = now().addingTimeInterval(Self.lateMemory); log.entries[order]!.parcel = nil
            if entry.device == "mac" { log.entries[order]!.unheard = true }
        }
        changed()
        try save()
        // With more changes to take back, it is told once they are.
        if log.entries[order] != nil { onLate(order, reason) }
        return true
    }

    /// The first order of the Mac itself refused after its answer that Ángel has not read. On disk: closing the app does not lose it.
    public var unheard: (order: String, title: String, reason: String)? {
        guard let (id, entry) = log.entries.lazy.filter({ $0.value.unheard == true }).min(by: { $0.value.at < $1.value.at }), let reason = entry.outcome.reason else { return nil }
        return (order: id, title: entry.title, reason: reason)
    }
    /// He has read it, or it no longer matters.
    public func heard(_ order: String) {
        guard log.entries[order]?.unheard == true else { return }
        log.entries[order]!.unheard = nil; try? save()
    }

    private static let half = "Una parte ya estaba hecha y no se pudo deshacer"
    private static func halfDone(_ reason: String) -> String { (reason.hasSuffix(".") ? String(reason.dropLast()) : reason) + ". " + half }
    private func fail(_ error: Error) { problem = error as? SyncTransportError ?? .blocked("No se pudo guardar el registro de sincronización") }
    private func changed() { behind = Set(transports.keys) }
    private func save() throws { try store.save(SyncCoding.encode(log)) }

    private func receive(_ name: String) async throws {
        guard let transport = transports[name] else { return }
        let batch = try await transport.orders(since: log.tokens[name])
        var next = log, here = Set<String>()
        for parcel in batch.parcels {
            here.insert(parcel.id)
            if next.entries[parcel.id] != nil { if next.entries[parcel.id]?.open == false { next.entries[parcel.id]?.open = true; next.entries[parcel.id]?.via = name; changed() }; continue }
            guard !next.inbox.contains(where: { $0.parcel.id == parcel.id }) else { continue }
            guard let header = try? SyncCoding.decode(SyncOrderHeader.self, parcel.data), header.id == parcel.id else {
                // Unreadable even as an order: said, never dropped in silence.
                next.entries[parcel.id] = Entry(outcome: .refused("La orden llegó dañada"), device: "", title: "", via: name, at: now()); changed()
                continue
            }
            next.inbox.append(Waiting(parcel: parcel, header: header, via: name))
        }
        var gone = Set(batch.removed).subtracting(here)
        if batch.complete { gone.formUnion(next.entries.filter { $0.value.open && $0.value.via == name && !here.contains($0.key) }.keys) }
        for id in gone where next.entries[id]?.open == true { next.entries[id]?.open = false; changed() }
        let old = now().addingTimeInterval(-Self.memory)
        next.entries = next.entries.filter { $0.value.open || $0.value.at > old || ($0.value.lateUntil ?? .distantPast) > now() }
        let yesterday = now().addingTimeInterval(-86400)
        for (id, entry) in next.entries where entry.parcel != nil && entry.at < yesterday { next.entries[id]?.parcel = nil }
        next.tokens[name] = batch.token
        guard !batch.parcels.isEmpty || !gone.isEmpty || next.tokens != log.tokens else { return }
        let previous = log; log = next
        do { try save() } catch { log = previous; throw error }
    }

    private func applyInbox() async throws {
        // One pass at a time, whoever asks.
        while applying { try? await Task.sleep(nanoseconds: 5_000_000) }
        applying = true; defer { applying = false }
        waiting = [:]
        if let unready = host.unready { for item in log.inbox { waiting[item.parcel.id] = unready }; return }
        log.inbox.sort { ($0.header.device, $0.header.number) < ($1.header.device, $1.header.number) }
        // Things a held order acts on: whatever comes later about them, from the same phone, waits behind it.
        var held: [String: Set<String>] = [:]
        // A gap means an earlier order of that phone is on its way.
        var stopped = Set<String>()
        for item in log.inbox {
            let header = item.header, device = header.device
            guard log.inbox.contains(where: { $0.parcel.id == header.id }), !stopped.contains(device) else { continue }
            if header.number > (log.arrived[device] ?? 0) + 1 { stopped.insert(device); continue }
            log.arrived[device] = max(log.arrived[device] ?? 0, header.number)
            func hold(_ reason: String) { waiting[header.id] = reason; held[device, default: []].formUnion(header.touches) }
            // Undoing something still waiting: neither is needed any more. Not with work: undoing an end goes on with the
            // session, and the hours before it still count.
            if let target = header.undoes ?? opposite(item), let waitingFor = log.inbox.first(where: { $0.parcel.id == target }), log.applying != target, !waitingFor.header.touches.contains("work") {
                if !waitingFor.steps.isEmpty, let order = try? SyncCoding.decode(SyncOrder.self, waitingFor.parcel.data) {
                    let result = try await takeBack(order, Set(waitingFor.steps), .done)
                    if case let .later(text) = result { hold(text); continue }
                    // It had been done, and that stays: whoever takes it back is told.
                    if result != .done { try settle(waitingFor, .done); try settle(item, result.outcome); continue }
                }
                try settle(waitingFor, .done); try settle(item, .done); continue
            }
            if !(held[device] ?? []).isDisjoint(with: header.touches) { hold("Espera a otra orden anterior"); continue }
            guard header.needs <= SyncVersion.current, let order = try? SyncCoding.decode(SyncOrder.self, item.parcel.data) else { hold(Self.updateText); continue }
            if let unready = host.sending(order.id) ?? host.unready(for: order.ops) { hold(unready); continue }
            // Undoing something that never happened.
            if let target = order.undoes, let entry = log.entries[target], entry.outcome != .done { try settle(item, .done); continue }
            let died = log.applying == order.id
            if !died { log.applying = order.id; try save() }
            var result = item.back != nil ? try await takeBack(order, Set(item.steps), item.back!)
                : try await apply(order, again: died || !item.steps.isEmpty, own: Set(item.steps))
            // Refused while the rest of it was being made.
            if item.back == nil, result == .done, let now = log.inbox.first(where: { $0.parcel.id == header.id }), let back = now.back {
                result = try await takeBack(order, Set(now.steps), back)
            }
            switch result {
            // It was being taken back and turns out to be done for good: done it is, and whoever takes it back is the one told.
            case .refused where item.back == .done, .conflict where item.back == .done: try settle(item, .done)
            case .done: try settle(item, .done)
            case let .conflict(text): try settle(item, .conflict(text))
            case let .refused(text): try settle(item, .refused(text))
            case let .later(text): log.applying = nil; try save(); hold(text)
            }
        }
    }
    /// The iPhone's «Deshacer» is one more gesture, the opposite one. Over an order still waiting it takes that one back, instead of both being
    /// made one after the other once the origin answers.
    private func opposite(_ item: Waiting) -> String? {
        let things = Set(item.header.touches)
        // One of them is still being taken back: this comes after, and is a change of its own.
        guard !log.inbox.contains(where: { $0.back != nil && $0.header.device == item.header.device && !things.isDisjoint(with: $0.header.touches) }) else { return nil }
        guard let before = log.inbox.last(where: { $0.header.device == item.header.device && $0.header.number < item.header.number && !things.isDisjoint(with: $0.header.touches) }),
              waiting[before.parcel.id] != nil, let was = try? SyncCoding.decode(SyncOrder.self, before.parcel.data), let order = try? SyncCoding.decode(SyncOrder.self, item.parcel.data) else { return nil }
        if case let .deleteTask(id, _, _)? = was.ops.first, case .createTask(id, _, _, _)? = order.ops.first, was.ops.count == 1, order.ops.count == 1 {
            // Begun with nothing of its own on its way, it is taking back the creation of the task: without it there would be none. This one makes it again, after.
            return before.steps.isEmpty || host.waits(was.id + "/0") ? was.id : nil
        }
        // Begun, with nothing of its own on its way and the task not there yet, it is bringing back one that was deleted: this one would find nothing to take
        // back, and the task would come afterwards. It waits its turn and deletes it.
        guard !was.ops.indices.contains(where: { index in
            guard case let .createTask(id, _, _, _) = was.ops[index] else { return false }
            return before.steps.contains(index) && !host.waits(was.id + "/\(index)") && host.task(id) == nil
        }) else { return nil }
        // The same changes the other way round, in whatever order they are said.
        guard let back = was.undoing(at: order.at), back.count == order.ops.count else { return nil }
        return Set(back) == Set(order.ops) ? was.id : nil
    }
    private func settle(_ item: Waiting, _ outcome: SyncOutcome) throws {
        // As it is now: its steps were noted while it was applied.
        let item = log.inbox.first { $0.parcel.id == item.parcel.id } ?? item
        log.inbox.removeAll { $0.parcel.id == item.parcel.id }
        var entry = Entry(outcome: outcome, device: item.header.device, title: item.header.title, via: item.via, at: now(), open: item.via != "")
        // Of one change alone there is no rest to take back.
        if outcome == .done, item.steps.count > 1 { entry.parcel = item.parcel; entry.made = item.steps }
        entry.dropped = item.dropped
        if item.late == true { entry.lateUntil = now().addingTimeInterval(Self.lateMemory) }
        let late = item.late == true || item.told == true && !answering.contains(item.parcel.id) ? outcome.reason : nil
        if late != nil, item.header.device == "mac" { entry.unheard = true }
        log.entries[item.parcel.id] = entry
        if log.applying == item.parcel.id { log.applying = nil }
        changed()
        try save()
        if let late { onLate(item.parcel.id, late) }
    }

    private enum Check: Equatable { case perform, already, stop(SyncResult) }

    /// Checks every change against what the Mac has now, and only then makes them.
    private func apply(_ order: SyncOrder, again: Bool, own: Set<Int>) async throws -> SyncResult {
        if let readings = order.reading, !again {
            for reading in readings where host.picture(of: reading.span).reading(reading.span, day: reading.day) != reading {
                return .conflict("El día ha cambiado desde que se leyó")
            }
        }
        var made = Set<String>(), steps: [SyncOp?] = [], own = own
        let dropped = Set(log.inbox.first { $0.parcel.id == order.id }?.dropped ?? []), never = order.undoes.flatMap { log.entries[$0]?.dropped } ?? []
        var over = Set<String>()
        let stays = begunHere(order.ops)
        for (index, op) in order.ops.enumerated() {
            // Regretted before it left, or the undo of one that was: it is as somebody else left it.
            if dropped.contains(index) || never.contains(order.ops.count - 1 - index) { steps.append(nil); continue }
            // Begun before, and its answer came while others went on.
            var more = false
            if case let .createTask(_, _, _, detail) = op { more = detail?.priority != nil || detail?.minutes != nil }
            if own.contains(index), host.has(order.id + "/\(index)", detail: more) {
                steps.append(nil)
                if case let .createTask(id, _, _, _) = op { made.insert(id) }
                continue
            }
            // What a block turned into («t-» and its id) is not made while the block is still there: it would be twice.
            var inDay = false
            if case let .createTask(id, _, _, _) = op, id.hasPrefix("t-"), case let block = String(id.dropFirst(2)), host.block(block, near: nil) != nil {
                inDay = !order.ops.contains { if case .removeBlock(block, _, _, _) = $0 { true } else { false } }
            }
            // Nor the block, when its task is in the list by now: refused once, turned into it and asked for again. He asked for a block, so it is said.
            if case let .createBlock(id, title, span, _) = op, case let task = "t-" + id, host.task(task)?.done == false, host.block(id, near: span.start) == nil,
               !order.ops.contains(where: { if case .deleteTask(task, _, _) = $0 { true } else { false } }) {
                let result = SyncResult.refused("«\(title)» ya está en la lista")
                return own.isEmpty ? result : try await takeBack(order, own, result.outcome)
            }
            // Not left yet, so nothing is seen of it, or it is seen as if it had: taking it back is asked for all the same.
            let waits = order.undoes.map { host.waits(Self.undone($0, order, index)) } ?? false
            switch waits ? .perform : inDay || waited(op, order) ? .already : check(op, made: made, undoing: order.undoes != nil, ended: over, stays: stays) {
            case .perform: steps.append(op); own.remove(index)
            case .already: steps.append(nil)
            case let .stop(result): return own.isEmpty ? result : try await takeBack(order, own, result.outcome)
            }
            switch op {
            case let .createTask(id, _, _, _), let .createBlock(id, _, _, _): made.insert(id)
            // One session at a time: this order ends the one that is open.
            case let .finishWork(id, _, _, _): made.insert("work"); over.insert(id)
            default: break
            }
        }
        var later: SyncResult?
        for (index, op) in steps.enumerated() {
            guard let op else { continue }
            let undone = order.undoes.map { Self.undone($0, order, index) }
            if let place = log.inbox.firstIndex(where: { $0.parcel.id == order.id }), !log.inbox[place].steps.contains(index) {
                log.inbox[place].steps.append(index); try save()
            }
            var step = SyncStep(op: op, id: order.id + "/\(index)", undoes: undone, ended: ended(op, order), until: until(op, order), ours: Self.ours(order), resumes: working(op, order).on, pauses: working(op, order).off)
            step.others = order.ops.contains { switch $0 { case .logWork, .unlogWork: false; default: true } } && !order.ops.contains { if case .unlogWork = $0 { true } else { false } }
            let result = await host.perform(step)
            switch result {
            case .done: own.insert(index)
            // Kept here and on its way: the rest of the order does not wait for it, or half of it would not be written anywhere.
            case .later where host.waits(order.id + "/\(index)"): own.insert(index); later = later ?? result
            // It waits as it is and goes on from here: what is made is found made.
            case .later: return result
            case .conflict, .refused: return try await takeBack(order, own, result.outcome)
            }
        }
        if let later { return later }
        let end = await host.finish(order.id)
        return end == .done ? .done : try await takeBack(order, own, end.outcome)
    }
    /// The step of `target` that this change of the order undoing it takes back: they go the other way round.
    private static func undone(_ target: String, _ order: SyncOrder, _ index: Int) -> String { target + "/\(order.ops.count - 1 - index)" }
    /// Whole or nothing: something was refused after others were made, so those go back, newest first.
    private func takeBack(_ order: SyncOrder, _ made: Set<Int>, _ why: SyncOutcome) async throws -> SyncResult {
        if let place = log.inbox.firstIndex(where: { $0.parcel.id == order.id }), log.inbox[place].back == nil {
            log.inbox[place].back = why; log.inbox[place].steps = made.sorted(); try save()
        }
        var left = false, gone = Set<String>()
        for step in made.sorted(by: >) where order.ops.indices.contains(step) {
            let id = order.id + "/\(step)"
            // What was taken away and could not come back is only in what it turned into: that stays. The calendar says it later, so it is waited for.
            if let twin = Self.twin(order.ops[step]), let taken = order.ops.first(where: { Self.removed($0) == twin }) {
                if !gone.contains(twin) {
                    if await host.finish(order.id) != .done { left = true }
                    if !there(taken) { gone.insert(twin) }
                }
                if gone.contains(twin) { left = true; continue }
            }
            // Not left yet: whatever the Mac shows meanwhile, it goes no further.
            if let withdrawn = await host.withdraw(id) { if case let .later(text) = withdrawn { return .later(text) }; continue }
            // A session that ended or stopped a while ago is not set going again by itself: he has gone on with something else.
            if why != .done, let at = Self.stopped(order.ops[step]), now().timeIntervalSince(at) > Self.fresh { left = left || order.ops.count > 1; continue }
            func lose() { if let thing = Self.removed(order.ops[step]) { gone.insert(thing) } }
            guard let back = order.ops[step].inverse(at: now()) ?? Self.again(order.ops[step]) else { lose(); left = left || order.ops.count > 1; continue }
            // Of one change alone, changed since by somebody else, there is no other part to speak of.
            switch check(back, made: [], undoing: true) { case .perform: break; case .already: continue; case let .stop(result):
                if order.ops.count == 1, why == .done, case .refused = result { return result }
                lose(); left = left || order.ops.count > 1; continue
            }
            switch await host.perform(SyncStep(op: back, id: id + "/back", undoes: id, ended: false, ours: Self.ours(order))) {
            case .done: break
            case let .later(text): return .later(text)
            case .conflict, .refused: lose(); left = true
            }
        }
        if await host.finish(order.id) != .done { left = true }
        // Its «no» may have come in between, when nobody was asking.
        if order.ops.count > 1, made.contains(where: { order.ops.indices.contains($0) && !there(order.ops[$0]) }) { left = true }
        guard left else { switch why { case .done: return .done; case let .conflict(text): return .conflict(text); case let .refused(text): return .refused(text) } }
        return .refused(Self.halfDone(why.reason ?? "Cancelada"))
    }
    private static func ours(_ order: SyncOrder) -> Bool { order.device == "mac" }
    /// How long after stopping a session it still goes on as if it had not stopped, when the order that stopped it is refused.
    private static let fresh: TimeInterval = 120
    private static func stopped(_ op: SyncOp) -> Date? { switch op { case let .pauseWork(_, _, _, at), let .finishWork(_, _, _, at): at; default: nil } }
    /// A task deleted has no «Deshacer» of its own, but whoever deleted it can make it again.
    private static func again(_ op: SyncOp) -> SyncOp? { if case let .deleteTask(id, title, due) = op { .createTask(id: id, title: title, due: due) } else { nil } }
    /// What the order took away is there after all: it came back, or never went.
    private func there(_ op: SyncOp) -> Bool {
        switch op {
        case let .removeBlock(id, _, span, _): host.block(id, near: span.start) != nil
        case let .deleteTask(id, _, _): host.task(id) != nil
        default: true
        }
    }
    private static func removed(_ op: SyncOp) -> String? { switch op { case let .removeBlock(id, _, _, _), let .deleteTask(id, _, _): id; default: nil } }
    /// The block that this new task was, or the task that this new block was.
    private static func twin(_ op: SyncOp) -> String? {
        switch op {
        case let .createTask(id, _, _, _): id.hasPrefix("t-") ? String(id.dropFirst(2)) : nil
        case let .createBlock(id, _, _, _): "t-" + id
        default: nil
        }
    }
    /// It ends sooner on the phone because of a pause and a meeting behind. With somebody else in it neither its hours nor its timer change here, whatever the
    /// phone thought they were: several pauses with no network each speak of the end the one before left. Nor if the Mac ends it at another time by now (begun
    /// late, its pauses are in it already): refusing that would take the pause, or the going on, with it.
    private func waited(_ op: SyncOp, _ order: SyncOrder) -> Bool {
        guard case let .changeBlock(id, from, to) = op, to.start == from.start, to.end < from.end, case let what = working(op, order), what.on || what.off else { return false }
        if host.keeps(id) { return true }
        guard let span = host.block(id, near: from.start)?.span else { return false }
        return span.start == from.start && span.end != from.end && span.end != to.end && !host.aside(id, from: from)
    }
    /// What the order does with the session of the block whose hours it changes.
    private func working(_ op: SyncOp, _ order: SyncOrder) -> (on: Bool, off: Bool) {
        guard case let .changeBlock(id, _, _) = op else { return (false, false) }
        let on = order.ops.contains { if case .startWork(id, _) = $0 { true } else { false } }
        return (on, !on && order.ops.contains { if case .pauseWork(id, _, _, _) = $0 { true } else { false } })
    }
    /// The end of the same block waiting behind a start.
    private func ended(_ op: SyncOp, _ order: SyncOrder) -> Bool {
        guard case let .startWork(block, _) = op else { return false }
        return log.inbox.contains { item in
            guard item.header.device == order.device, item.header.number > order.number,
                  let later = try? SyncCoding.decode(SyncOrder.self, item.parcel.data) else { return false }
            return later.ops.contains { op in if case .finishWork(block, _, _, _) = op { true } else { false } }
        }
    }

    /// Where the stretch a start begins stopped: the first pause or end of that block waiting behind it.
    private func until(_ op: SyncOp, _ order: SyncOrder) -> Date? {
        guard case let .startWork(block, at) = op else { return nil }
        let later = log.inbox.filter { $0.header.device == order.device && $0.header.number > order.number }.sorted { $0.header.number < $1.header.number }
        let next = ([order] + later.compactMap { try? SyncCoding.decode(SyncOrder.self, $0.parcel.data) }).flatMap(\.ops)
        return next.lazy.compactMap { op -> Date? in
            switch op { case .pauseWork(block, _, _, let stop) where stop >= at, .finishWork(block, _, _, let stop) where stop >= at: stop; default: nil }
        }.first
    }

    /// Begun on both: the order begins what is already begun here, and does not end it before. It goes on at its hour, and nobody makes room for it: whose
    /// hour does not change. Everybody's, if all the others go later the same day from behind it; with one that does not, he asked for something else in the
    /// same order, and only this one stays: a gap at most, never two at once. Going on after a pause (or taking the pause back) asks for the same start, but
    /// never for another beginning: what it moves is moved.
    private func begunHere(_ ops: [SyncOp]) -> (String) -> Bool {
        guard let id = host.work()?.block, let begins = ops.firstIndex(where: { if case .startWork(id, _) = $0 { true } else { false } }),
              !ops[..<begins].contains(where: { if case .finishWork(id, _, _, _) = $0 { true } else { false } }),
              let (was, new) = ops.lazy.compactMap({ op -> (Date, Date)? in if case .changeBlock(id, let from, let to) = op, from.start != to.start { (from.start, to.start) } else { nil } }).first
        else { return { _ in false } }
        let pushed = ops.allSatisfy { op in
            guard case let .changeBlock(block, from, to) = op, block != id else { return true }
            return from.start >= min(was, new) && to.start > from.start && host.sameDay(from.start, new) && host.sameDay(to.start, from.start)
        }
        return { pushed || $0 == id }
    }

    /// The rule for «both changed it»: a change goes ahead only over the value the phone saw. No clock decides; the Mac's
    /// value stays and the phone is told, with its own still at hand to insist.
    /// `ended`: the blocks whose session the same order has ended before this change. `stays`: whose hour does not change (`begunHere`).
    private func check(_ op: SyncOp, made: Set<String>, undoing: Bool, ended: Set<String> = [], stays: (String) -> Bool = { _ in false }) -> Check {
        switch op {
        // Created and cut before its project's details followed: again, and only what is missing is made.
        case let .createTask(id, _, _, detail): return host.task(id) == nil || detail?.priority != nil || detail?.minutes != nil ? .perform : .already
        case let .completeTask(id, done):
            guard let task = host.task(id) else { return made.contains(id) ? .perform : done ? .already : .stop(.refused("La tarea ya no existe")) }
            guard task.done == done, !host.moving(id) else { return .perform }
            return !done ? host.stays(id).map { Check.stop(.refused($0)) } ?? .already : .already
        case let .setDue(id, from, to):
            guard let task = host.task(id) else { return made.contains(id) ? .perform : .stop(.refused("La tarea ya no existe")) }
            if task.due == to { return .already }
            return task.due == from ? .perform : .stop(.conflict(task.due.map { "En el Mac está para el \(Self.day($0))" } ?? "En el Mac está sin fecha"))
        case let .setTitle(id, from, to):
            guard let task = host.task(id) else { return made.contains(id) ? .perform : .stop(.refused("La tarea ya no existe")) }
            return task.title == to ? .already : task.title == from ? .perform : .stop(.conflict("En el Mac se llama «\(task.title)»"))
        case let .setPriority(id, _, from, to):
            guard let task = host.task(id) else { return made.contains(id) ? .perform : .stop(.refused("La tarea ya no existe")) }
            return task.priority == to ? .already : task.priority == from ? .perform : .stop(.conflict("En el Mac tiene otra prioridad"))
        case let .placeTask(id, _, from, to):
            guard let task = host.task(id) else { return made.contains(id) ? .perform : .stop(.refused("La tarea ya no existe")) }
            guard let now = task.bucket, now != from else { return task.bucket == to ? .already : .perform }
            if now == to { return .already }
            // Time and work move a task by themselves among the others; only he puts it in these two.
            return undoing || !["waiting", "someday"].contains(now) ? .perform : .stop(.conflict(now == "waiting" ? "En el Mac está en «Esperando»" : "En el Mac está en «Algún día»"))
        case let .editBlock(id, at, from, to):
            guard let block = host.block(id, near: at) else { return made.contains(id) ? .perform : .stop(.refused("El bloque ya no existe")) }
            guard block.own else { return .stop(.refused("Este bloque no se puede cambiar")) }
            return from.title == to.title || block.title == from.title || block.title == to.title ? .perform : .stop(.conflict("En el Mac se llama «\(block.title)»"))
        case let .claimTask(id, _, _, taken):
            if host.free(id) { return taken ? .perform : .already }
            guard host.task(id) != nil else { return taken ? .stop(.conflict("Ya la tiene otra persona")) : .already }
            return taken ? .already : .perform
        case let .deleteTask(id, title, due):
            guard let task = host.task(id) else { return .already }
            // Undoing never takes away what Ángel did with it afterwards.
            // Made where it could not come back, this Mac wrote how often in its name: that is not his.
            let own = undoing && [" (cada ", " (entre semana)"].contains { task.title.hasPrefix(title + $0) } && task.title.hasSuffix(")") && !task.title.dropFirst(title.count + 2).dropLast().contains { "()".contains($0) }
            return (task.title == title || own) && task.due == due ? .perform : .stop(.conflict("«\(task.title)» ha cambiado después"))
        case let .createBlock(id, _, span, _): return host.block(id, near: span.start) == nil ? .perform : .already
        case let .changeBlock(id, from, to):
            guard let block = host.block(id, near: from.start) else { return made.contains(id) ? .perform : .stop(.refused("El bloque ya no existe")) }
            // There by itself is not there because he asked: said, it is his and nothing takes it back.
            if block.span == to { return host.lent(id, from: from, to: to) || host.aside(id, from: from) ? .perform : .already }
            if stays(id) { return .already }
            // Begun here before the phone knew: its hours are the ones of what is being done, and moving them would move the timer and push what comes
            // after. A later end is fine («+15 min»).
            if to.start != from.start, host.work()?.block == id, !ended.contains(id) { return .stop(.refused("Ya está empezado, así que sigue a su hora")) }
            guard block.movable else { return .stop(.refused("Este bloque ya no se mueve desde aquí: cámbialo en el Mac")) }
            return block.span == from || host.aside(id, from: from) ? .perform : .stop(.conflict("En el Mac está a otra hora"))
        case let .removeBlock(id, _, span, _):
            guard let block = host.block(id, near: span.start) else { return .already }
            if undoing, host.work()?.block == id { return .stop(.conflict("«\(block.title)» está en marcha")) }
            guard block.movable else { return .stop(.refused("Este bloque ya no se quita desde aquí: bórralo en el Mac")) }
            return block.span == span || host.aside(id, from: span) ? .perform : .stop(.conflict("En el Mac está a otra hora"))
        case let .startWork(id, at):
            if let work = host.work(), !made.contains("work") {
                if work.block == id { return work.running ? .already : .perform }
                return .stop(.conflict("En el Mac hay otra sesión en marcha: \(work.title)"))
            }
            return undoing || (host.block(id, near: at) ?? host.block(id, near: nil)) != nil || made.contains(id) ? .perform : .stop(.refused("El bloque ya no existe"))
        // Time worked is always taken, whatever happened to its block.
        case .correctTime, .describePause, .pauseWork, .finishWork, .logWork, .unlogWork, .addReminder, .removeReminder, .note: return .perform
        // Only what differs changes, over whatever is there.
        case .setPlan: return .perform
        }
    }
    static func day(_ due: SyncDue) -> String {
        let parts = due.day.split(separator: "-").compactMap { Int($0) }
        let months = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
        guard parts.count == 3, (1...12).contains(parts[1]) else { return due.day }
        return "\(parts[2]) de \(months[parts[1] - 1])" + (due.time.map { " a las " + $0 } ?? "")
    }

    private func publish() async throws -> Bool {
        // Half loaded, it would show the phone an empty day.
        guard host.unready == nil else { return true }
        let picture = host.picture()
        if published.map({ $0.picture != picture || $0.waiting != waiting }) ?? true { changed() }
        guard !behind.isEmpty else { return true }
        // The number is spent before the photo leaves: two different photos never share one.
        log.number += 1
        try save()
        let recent = now().addingTimeInterval(-Self.memory)
        let answers = log.entries.filter { ($0.value.open && $0.value.at > recent) || ($0.value.lateUntil ?? .distantPast) > now() }
            .map { SyncAnswer(order: $0.key, device: $0.value.device, outcome: $0.value.outcome, late: $0.value.lateUntil != nil, title: $0.value.title) }
            .sorted { $0.order < $1.order }
        let photo = try SyncCoding.encode(SyncPhoto(log: log.created, number: log.number, takenAt: now(), picture: picture, answers: answers, waiting: waiting))
        published = (picture, waiting)
        // What changes while a photo is on its way marks every transport again.
        let targets = behind; behind = []
        var worked = true
        for name in targets.sorted() {
            do { try await transports[name]?.publish(photo) } catch { behind.insert(name); fail(error); worked = false }
        }
        return worked
    }
}
