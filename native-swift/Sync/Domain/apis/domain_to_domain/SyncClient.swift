import Foundation

/// An order that did not go through. It keeps the whole order, so what Ángel wrote is still there to try again.
public struct SyncNotice: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String, reason: String
    /// What the Mac has now is another change of the same thing (not an error).
    public var conflict: Bool
    /// nil: refused late, when the phone no longer kept it.
    public var order: SyncOrder?
}

/// A client's end (the iPhone, Claude's local server): every gesture is on disk before it shows, shows at once over the last photo, and leaves the queue only
/// when a photo says the Mac has it. Use from the main actor.
@MainActor public final class SyncClient {
    struct Queue: Codable {
        var version = SyncVersion.current
        var device = UUID().uuidString, next = 1
        var pending: [SyncOrder] = []
        /// Answered and waiting to be taken away from the transport.
        var settled: [String] = []
        /// The last orders that went through, so «Deshacer» works after their answer.
        var recent: [SyncOrder] = []
        var notices: [SyncNotice] = []
        /// Late refusals already shown, with what they said, while the photo repeats them.
        var seen: [String] = []
        /// Blocks of a day that is over in the last photo, while a change to them is on its way: yesterday's moved to today would vanish until the Mac had it.
        /// As the Mac last showed them, with the session of one of them.
        var kept: SyncPicture?
        /// Of the last orders made with one: written with them, it tells whether they were saved (`saved`).
        var mark: String?
    }
    public enum Failure: Error { case newerQueue, unknownOrder, notUndoable }

    /// What the screen shows: the last photo with this phone's pending changes on top (only these until the first photo).
    public private(set) var picture = SyncPicture(days: SyncSpan(start: .init(timeIntervalSince1970: 0), end: .init(timeIntervalSince1970: 0)))
    /// When the Mac took the last photo; nil until the first one.
    public var photoAt: Date? { photo?.takenAt }
    /// Orders the Mac has not answered yet.
    public var pending: [SyncOrder] { queue.pending }
    /// The last ones it took.
    public var taken: [SyncOrder] { queue.recent }
    /// Why the Mac holds one of them, by order id.
    public var waiting: [String: String] { photo?.waiting ?? [:] }
    /// What did not go through; each stays until `dismiss` or `retry`.
    public var notices: [SyncNotice] { queue.notices }
    /// The photo comes from a newer Mac app: update the phone. Orders keep going out.
    public private(set) var needsUpdate = false
    /// The last error of the transport; nil after a sync that worked.
    public private(set) var problem: SyncTransportError?
    /// After every change of the above.
    public var onChange: () -> Void = {}

    /// The number the next order will have.
    public var queueNext: Int { queue.next }
    /// Whether the last orders made with a mark are those: they were saved before the app died. The number does not tell, another order may have it.
    public func saved(_ mark: String) -> Bool { queue.mark == mark }
    private let transport: SyncTransport, queueStore: SyncStore, photoStore: SyncStore, now: () -> Date
    private var queue: Queue, photo: SyncPhoto?
    private var syncing = false, again = false

    /// Throws when the queue is there but cannot be read: it is never replaced by an empty one.
    public init(transport: SyncTransport, queue queueStore: SyncStore, photo photoStore: SyncStore, now: @escaping () -> Date = Date.init) throws {
        self.transport = transport; self.queueStore = queueStore; self.photoStore = photoStore; self.now = now
        if let data = try queueStore.load() {
            struct Version: Decodable { var version: Int }
            guard try SyncCoding.decode(Version.self, data).version <= SyncVersion.current else { throw Failure.newerQueue }
            queue = try SyncCoding.decode(Queue.self, data)
        } else {
            queue = Queue(); try queueStore.save(SyncCoding.encode(queue))
        }
        // The photo is only a copy: unreadable, the next one replaces it.
        photo = ((try? photoStore.load()) ?? nil).flatMap { try? SyncCoding.decode(SyncPhoto.self, $0) }
        if let photo { try? absorb(photo) }
        redraw()
    }
    public convenience init(transport: SyncTransport, folder: URL) throws {
        try self.init(transport: transport, queue: SyncFile(folder.appendingPathComponent("queue.json")), photo: SyncFile(folder.appendingPathComponent("photo.json")))
    }

    /// One gesture. On return it is on disk and in `picture`; it throws when it could not be saved, and then nothing changed.
    /// Call `sync()` afterwards.
    /// `reading`: the days whose state the gesture was decided on (`picture.reading(of:)`); if any changed by the time the
    /// Mac gets it, the whole order is refused as a conflict. Without it, only what each change touches is compared.
    @discardableResult public func perform(_ ops: [SyncOp], reading: [SyncReading] = [], undoes: String? = nil, title: String? = nil) throws -> SyncOrder {
        let order = SyncOrder(device: queue.device, number: queue.next, at: now(), ops: ops, reading: reading, undoes: undoes, title: title)
        try change { $0.next += 1; $0.pending.append(order) }
        return order
    }
    /// Several orders, all on disk or none: each is refused or done by itself. One that puts back exactly what another moved is its «Deshacer»,
    /// also when who asks only knows how the day was: the Mac takes back what that one wrote, and nothing done since.
    @discardableResult public func perform(all list: [(ops: [SyncOp], title: String)], mark: String? = nil) throws -> [SyncOrder] {
        let orders = list.enumerated().map { place, one in
            let back = undone(by: one.ops)
            return SyncOrder(device: queue.device, number: queue.next + place, at: now(), ops: back?.ops ?? one.ops, undoes: back?.id, title: one.title)
        }
        guard !orders.isEmpty else { return [] }
        try change { $0.next += orders.count; $0.pending += orders; if let mark { $0.mark = mark } }
        return orders
    }
    /// The last order that `ops` takes back whole, and its way back in its own order. Only one that moved something: the rest is asked for as it is.
    private func undone(by ops: [SyncOp]) -> (id: String, ops: [SyncOp])? {
        let asked = queue.recent + queue.pending, wanted = Set(ops)
        return asked.reversed().lazy.compactMap { order -> (id: String, ops: [SyncOp])? in
            guard order.undoes == nil, !asked.contains(where: { $0.undoes == order.id }), order.ops.contains(where: { op in
                switch op { case .setDue, .changeBlock: true; default: false }
            }), let back = order.undoing(at: self.now()), Set(back) == wanted else { return nil }
            return (order.id, back)
        }.first
    }
    /// «Deshacer» of one gesture, sent or not, answered or not.
    @discardableResult public func undo(_ id: String) throws -> SyncOrder {
        guard let order = (queue.pending + queue.recent).first(where: { $0.id == id }) else { throw Failure.unknownOrder }
        guard let ops = order.undoing(at: now()) else { throw Failure.notUndoable }
        return try perform(ops, undoes: id, title: order.title)
    }
    /// How an order ended; nil while the Mac has not answered (or it is no longer among the last ones).
    public func outcome(of id: String) -> SyncOutcome? {
        if let notice = queue.notices.first(where: { $0.id == id }) { return notice.conflict ? .conflict(notice.reason) : .refused(notice.reason) }
        return queue.recent.contains { $0.id == id } ? .done : nil
    }
    /// Asks again for what was refused, now over what the Mac has.
    @discardableResult public func retry(_ notice: String) throws -> SyncOrder? {
        guard let old = queue.notices.first(where: { $0.id == notice })?.order else { return nil }
        let picture = picture
        let ops = old.ops.map { op -> SyncOp in
            switch op {
            case let .setDue(task, from, to): .setDue(task: task, from: picture.tasks.first { $0.id == task }.map(\.due) ?? from, to: to)
            case let .changeBlock(id, from, to): .changeBlock(id: id, from: picture.blocks.first { $0.id == id }?.span ?? from, to: to)
            case let .setTitle(task, from, to): .setTitle(task: task, from: picture.tasks.first { $0.id == task }?.title ?? from, to: to)
            case let .setPriority(task, title, from, to): .setPriority(task: task, title: title, from: picture.tasks.first { $0.id == task }?.priority ?? from, to: to)
            case let .placeTask(id, title, from, to): .placeTask(id: id, title: title, from: picture.tasks.first { $0.id == id }?.bucket ?? from, to: to)
            case let .editBlock(id, at, from, to):
                // It did not change the name: the one it has now, given since, stays.
                { now in .editBlock(id: id, at: at, from: SyncBlockText(title: now, tasks: from.tasks), to: SyncBlockText(title: from.title == to.title ? now : to.title, tasks: to.tasks)) }(picture.blocks.first { $0.id == id }?.title ?? from.title)
            case let .removeBlock(id, title, span, tasks): .removeBlock(id: id, title: title, span: picture.blocks.first { $0.id == id }?.span ?? span, tasks: tasks)
            case let .startWork(block, _): .startWork(block: block, at: now())
            default: op
            }
        }
        let order = SyncOrder(device: queue.device, number: queue.next, at: now(), ops: ops, title: old.title)
        try change { $0.next += 1; $0.pending.append(order); $0.notices.removeAll { $0.id == notice } }
        return order
    }
    public func dismiss(_ notice: String) throws { try change { $0.notices.removeAll { $0.id == notice } } }

    /// Sends what is pending and reads the photo. Safe to call at any time: calls while one runs join into one more pass.
    /// True when both ways worked.
    @discardableResult public func sync() async -> Bool {
        if syncing { again = true; return problem == nil }
        syncing = true; defer { syncing = false }
        repeat {
            again = false
            do {
                // The whole queue, in order, every time: whatever got lost on the way is there again.
                if !queue.pending.isEmpty { try await transport.send(queue.pending.map(SyncParcel.init)) }
                if let data = try await transport.photo() { try receive(data) }
                // A queue that could not be saved with its photo is settled now.
                if let photo, queue.pending.contains(where: { order in photo.answers.contains { $0.order == order.id } }) { try absorb(photo); redraw() }
                if !queue.settled.isEmpty {
                    let ids = queue.settled
                    try await transport.remove(ids)
                    try change { $0.settled.removeAll(where: ids.contains) }
                }
                problem = nil
            } catch { problem = error as? SyncTransportError ?? .offline(after: nil) }
        } while again && problem == nil
        onChange()
        return problem == nil
    }

    private func receive(_ data: Data) throws {
        struct Needs: Decodable { var needs: Int }
        guard try SyncCoding.decode(Needs.self, data).needs <= SyncVersion.current else { needsUpdate = true; return }
        let new = try SyncCoding.decode(SyncPhoto.self, data)
        needsUpdate = false
        guard new.isNewer(than: photo) else { return }
        // The photo first. If the app dies before the queue follows, it opens with a picture that has everything, and the
        // answers in it settle the queue then; the other way round it would open on an old picture with changes missing.
        let kept = keeping(new)
        if kept != queue.kept { var next = queue; next.kept = kept; try queueStore.save(SyncCoding.encode(next)); queue = next }
        try photoStore.save(data)
        photo = new
        defer { redraw() }
        try absorb(new)
    }
    /// Takes out of the queue what the photo answers.
    private func absorb(_ new: SyncPhoto) throws {
        let answers = Dictionary(new.answers.map { ($0.order, $0) }, uniquingKeysWith: { a, _ in a })
        var next = queue
        for order in queue.pending { guard let answer = answers[order.id] else { continue }
            next.pending.removeAll { $0.id == order.id }; next.settled.append(order.id)
            if answer.late { next.seen.append(Self.said(answer)) }
            if let reason = answer.outcome.reason { next.notices.append(notice(answer, reason, order)) }
            else { next.recent = (next.recent + [order]).suffix(50) }
        }
        let mine = new.answers.filter { answer in answer.device == queue.device && !queue.pending.contains { $0.id == answer.order } }
        for answer in mine {
            // Answered before and its record is there again (a late repeat): away with it once more.
            guard answer.late else { if !next.settled.contains(answer.order) { next.settled.append(answer.order) }; continue }
            // The order alone: written before it kept what was said.
            guard !next.seen.contains(answer.order), !next.seen.contains(Self.said(answer)), let reason = answer.outcome.reason else { continue }
            // Said again when there is more to say: something of it could not go back.
            let order = next.recent.first { $0.id == answer.order } ?? next.notices.first { $0.id == answer.order }?.order
            next.recent.removeAll { $0.id == answer.order }; next.notices.removeAll { $0.id == answer.order }
            next.seen.append(Self.said(answer)); next.notices.append(notice(answer, reason, order))
        }
        next.seen.removeAll { said in !new.answers.contains { $0.late && ($0.order == said || Self.said($0) == said) } }
        next.kept = Self.part(carried(new), of: next.pending)
        try queueStore.save(SyncCoding.encode(next))
        queue = next
    }
    /// What of the last photo `new` no longer shows and an order still changes, besides what was kept: until `new` is on disk nothing kept goes away.
    /// Only `carried` knows, once the Mac's answers are on them, which belong to a day that is over.
    private func keeping(_ new: SyncPhoto) -> SyncPicture? {
        guard !queue.pending.isEmpty, var old = photo?.picture else { return queue.kept }
        let there = Set(new.picture.blocks.map(\.id))
        old.blocks.removeAll { there.contains($0.id) }
        guard var kept = Self.part(old, of: queue.pending) else { return queue.kept }
        kept.blocks += queue.kept?.blocks.filter { block in !kept.blocks.contains { $0.id == block.id } } ?? []
        kept.work = kept.work ?? queue.kept?.work
        return kept
    }
    private static func part(_ picture: SyncPicture, of orders: [SyncOrder]) -> SyncPicture? {
        let touched = Set(orders.flatMap(\.touches)), blocks = picture.blocks.filter { touched.contains($0.id) }
        return blocks.isEmpty ? nil : SyncPicture(days: picture.days, blocks: blocks, work: picture.work.flatMap { work in blocks.contains { $0.id == work.block } ? work : nil })
    }
    /// The kept blocks, and those made here that `photo` is already too late to show, with what it says the Mac has done to them.
    private func carried(_ photo: SyncPhoto) -> SyncPicture {
        var kept = queue.kept ?? SyncPicture(days: photo.picture.days)
        let done = Set(photo.answers.filter { $0.outcome == .done }.map(\.order))
        queue.pending.filter { done.contains($0.id) }.forEach { kept.apply($0) }
        let there = Set(photo.picture.blocks.map(\.id))
        kept.blocks.removeAll { there.contains($0.id) || $0.span.end > photo.picture.days.start }
        return kept
    }
    private static func said(_ answer: SyncAnswer) -> String { answer.order + "\n" + (answer.outcome.reason ?? "") }
    private func notice(_ answer: SyncAnswer, _ reason: String, _ order: SyncOrder?) -> SyncNotice {
        var conflict = false
        if case .conflict = answer.outcome { conflict = true }
        return SyncNotice(id: answer.order, title: order.flatMap { $0.title.isEmpty ? nil : $0.title } ?? answer.title, reason: reason, conflict: conflict, order: order)
    }

    private func change(_ edit: (inout Queue) -> Void) throws {
        var next = queue; edit(&next)
        try queueStore.save(SyncCoding.encode(next))
        queue = next; redraw()
    }
    private func redraw() {
        var base = photo?.picture ?? SyncPicture(days: SyncSpan(start: .init(timeIntervalSince1970: 0), end: .init(timeIntervalSince1970: 0)))
        let answered = Set(photo?.answers.map(\.order) ?? [])
        if let photo, !queue.pending.isEmpty { base.blocks = carried(photo).blocks + base.blocks }
        picture = queue.pending.filter { !answered.contains($0.id) }.reduce(into: base) { $0.apply($1) }
        onChange()
    }
}
