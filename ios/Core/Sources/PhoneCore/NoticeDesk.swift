import Foundation

/// What the system has of one notice, as far as the rules care.
public struct NoticeRecord: Equatable, Sendable {
    public var id: String, title: String, body: String, buttons: String, block: BlockNotice?
    /// When it comes. nil: it is coming out right now.
    public var next: Date?
    /// Asked for when notices spoke at another level.
    public var old: Bool
    public init(id: String, title: String, body: String, buttons: String, block: BlockNotice? = nil, next: Date? = nil, old: Bool = false) {
        self.id = id; self.title = title; self.body = body; self.buttons = buttons; self.block = block; self.next = next; self.old = old
    }
}
/// The notification centre: iOS's (`Notices`), or one in memory that can refuse.
@MainActor public protocol NoticeCentre: AnyObject {
    func waiting() async -> [NoticeRecord]
    func given() async -> [NoticeRecord]
    /// Throws when iOS refuses it, that may do so having said it was allowed: it is not there then. One with the same name is replaced.
    func add(_ notice: PlannedNotice, now: Date) async throws
    func cancel(_ ids: [String])
    func withdraw(_ ids: [String])
}

/// Makes the centre say what the agenda says. What was refused is never taken for given: it is owed, and asked for again each time while its block waits.
@MainActor public final class NoticeDesk {
    /// Two refusals closer than this are one: opening the app looks two or three times in a row.
    public static let pause: TimeInterval = 5
    private unowned let centre: any NoticeCentre
    private let memory: NoticeMemory
    /// Times, with him looking, that iOS took none and the next one to come was missing.
    public private(set) var refusals = 0
    private var since = Date.distantPast
    /// Worth asking once more after `pause`: just allowed, iOS may take a while to know. Only after the first refusal, and never from the background.
    public private(set) var again = false
    public init(_ centre: any NoticeCentre, memory: NoticeMemory) { self.centre = centre; self.memory = memory }
    /// They are off, by him: nothing is failing.
    public func off() { refusals = 0; again = false }

    /// Not read is not empty: what there is stays, and nothing new is owed. It is looked at again when it can be read.
    public func place(_ store: any AgendaStore, now: Date, _ calendar: Calendar, counts: Bool) async {
        if let agenda = try? store.read() { await place(agenda, now: now, calendar, counts: counts) }
    }
    /// `counts`: a refusal in the background may be a passing one, and says nothing.
    public func place(_ agenda: Agenda, now: Date, _ calendar: Calendar, counts: Bool) async {
        // What it said is no longer so: begun here or on the Mac, moved, deleted.
        centre.withdraw(await centre.given().filter { given in given.block.map { !agenda.stands($0, now: now) && agenda.knows($0.id) } ?? false }.map(\.id))
        let waiting = await centre.waiting(), has = Dictionary(waiting.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), before = memory.owed.union(has.keys)
        let plan = NoticePlan.make(agenda, now: now, calendar, pending: before, known: memory.known), wanted = Set(plan.map(\.id))
        let stale = waiting.filter { !wanted.contains($0.id) && agenda.knows($0) }.map(\.id), new = plan.filter { notice in has[notice.id].map { !Self.same($0, notice) } ?? true }
        // The new ones first, so that he is never without; unless iOS, over its 64, would choose which to drop.
        let full = waiting.count + new.count > 64
        if full { centre.cancel(stale) }
        /// What iOS has after this.
        var there = wanted.intersection(has.keys), taken: [PlannedNotice] = [], refused = false
        for notice in new {
            do { try await centre.add(notice, now: now); taken.append(notice); there.insert(notice.id) } catch {
                refused = true
                if let old = has[notice.id], !Self.stillTrue(old, notice) { centre.cancel([old.id]); there.remove(old.id) }
            }
        }
        if !full { centre.cancel(stale) }
        memory.remember(taken.compactMap { $0.block?.key }, now: now)
        memory.owe(Set(agenda.blocks.filter { agenda.owes($0, now: now) }.map { BlockNotice($0).key }).intersection(before.union(wanted)).subtracting(there).union(memory.owed.filter { !agenda.knows(BlockNotice.block(of: $0)) }))
        if refused, taken.isEmpty, let next = plan.first, !there.contains(next.id) {
            if counts, refusals == 0 || now.timeIntervalSince(since) >= Self.pause { refusals += 1; since = now }
        } else { refusals = 0 }
        again = counts && refusals == 1
    }
    /// The one there was, when iOS refuses the new one of the same name, stays only if it will be true when it comes: the same words, and a block not to begin before
    /// then (the wait for the Mac does not count). A date says «hoy»: only on its day.
    private static func stillTrue(_ old: NoticeRecord, _ new: PlannedNotice) -> Bool {
        guard old.title == new.title, old.body == new.body, let next = old.next else { return old.next == nil }
        return new.block == nil ? abs(next.timeIntervalSince(new.at)) < 1 : next > new.at.addingTimeInterval(-NoticePlan.patience - 1)
    }
    private static func same(_ old: NoticeRecord, _ new: PlannedNotice) -> Bool {
        // Coming out right now: asked for again it would sound twice.
        old.next.map { abs($0.timeIntervalSince(new.at)) < 1 } ?? true && !old.old && old.title == new.title && old.body == new.body && old.buttons == new.buttons && old.block == new.block
    }
}
extension Agenda {
    /// Begun again from nothing and without the Mac's day (`alone`), what is not here may still be so: only of what is here, or he has taken away since, can it be
    /// said that it no longer is.
    func knows(_ id: String) -> Bool { alone != true || block(id) != nil || task(id) != nil || reminders.contains { $0.id == id } || removed?.contains(id) == true }
    fileprivate func knows(_ notice: NoticeRecord) -> Bool {
        if alone != true { return true }
        if let block = notice.block { return knows(block.id) }
        return (tasks.map(\.id) + reminders.map(\.id) + (removed ?? [])).contains { notice.id == "vence-" + $0 || notice.id.hasPrefix($0 + "-") }
    }
}
extension PlannedNotice {
    /// Its buttons, by the name of their group.
    public var buttons: String { offer != nil ? "regalo" : block.map { $0.join != nil ? "reunion" : later ? "bloque" : "bloque-justo" } ?? "" }
}
