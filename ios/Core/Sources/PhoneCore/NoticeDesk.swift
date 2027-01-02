import Foundation

/// What the system has of one notice, as far as the rules care.
public struct NoticeRecord: Equatable, Sendable {
    public var id: String, title: String, body: String, buttons: String, block: BlockNotice?, things: [String]
    /// When it comes. nil: it is coming out right now.
    public var next: Date?
    /// Asked for when notices spoke at another level.
    public var old: Bool
    public init(id: String, title: String, body: String, buttons: String, block: BlockNotice? = nil, things: [String] = [], next: Date? = nil, old: Bool = false) {
        self.id = id; self.title = title; self.body = body; self.buttons = buttons; self.block = block; self.things = things; self.next = next; self.old = old
    }
}
/// The notification centre: iOS's (`Notices`), or one in memory that can refuse.
@MainActor public protocol NoticeCentre: AnyObject {
    func waiting() async -> [NoticeRecord]
    func given() async -> [NoticeRecord]
    /// Throws when iOS refuses it, that may do so having said it was allowed: it is not there then. One with the same name is replaced.
    func add(_ notice: PlannedNotice, now: Date) async throws
    /// In the place of the given one of that name, on the list: no sound, no banner, the screen dark.
    func correct(_ notice: PlannedNotice) async
    /// The given one of that name on top again, as it is, and as quietly.
    func lift(_ id: String) async
    func cancel(_ ids: [String])
    func withdraw(_ ids: [String])
}

/// Makes the centre say what the agenda says. What was refused is never taken for given: it is owed, and asked for again each time while its block waits.
@MainActor public final class NoticeDesk {
    /// Two refusals closer than this are one: opening the app looks two or three times in a row.
    public static let pause: TimeInterval = 5
    private unowned let centre: any NoticeCentre
    private let memory: NoticeMemory
    /// Times, with him looking, that iOS took none, and what is missing is the next one to come, or not only what it had refused while taking others.
    public private(set) var refusals = 0
    private var since = Date.distantPast
    /// Worth asking once more after `pause`: just allowed, iOS may take a while to know. Only after the first refusal, and never from the background.
    public private(set) var again = false
    public init(_ centre: any NoticeCentre, memory: NoticeMemory) { self.centre = centre; self.memory = memory }
    /// They are off, by him: nothing is failing.
    public func off() { refusals = 0; again = false }

    /// Not read is not empty: what there is stays, and nothing new is owed. It is looked at again when it can be read.
    public func place(_ store: any AgendaStore, people: [Reminder]? = nil, now: Date, _ calendar: Calendar, counts: Bool) async {
        if var agenda = try? store.read() { agenda.people = people; await place(agenda, now: now, calendar, counts: counts) }
    }
    /// `counts`: a refusal in the background may be a passing one, and says nothing.
    public func place(_ agenda: Agenda, now: Date, _ calendar: Calendar, counts: Bool) async {
        // What it said is no longer so: begun here or on the Mac, moved, done, deleted. Of a list, what is left.
        var covered = false
        for given in await centre.given() where agenda.knows(given) {
            if let block = given.block { if !agenda.stands(block, now: now) { centre.withdraw([given.id]) } }
            else if let again = NoticePlan.again(given.id, given.things, agenda, said: memory.said, now: now, calendar) { if again.title != given.title || again.body != given.body || again.buttons != given.buttons { await centre.correct(again); covered = true } }
            else { centre.withdraw([given.id]) }
        }
        // What is put right goes on top, and hid the block's, that is the one with «Empezar».
        if covered { for given in await centre.given().filter({ $0.block != nil }).sorted(by: { $0.block!.start < $1.block!.start }) { await centre.lift(given.id) } }
        let waiting = await centre.waiting(), has = Dictionary(waiting.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), before = memory.owed.union(has.keys)
        // Without the contacts it is not known whether a birthday has been said already under its mark: a new one waits for the app.
        let plan = NoticePlan.make(agenda, now: now, calendar, pending: before, known: memory.known, said: memory.said).filter { agenda.people != nil || has[$0.id] != nil || $0.ahead?.key.hasPrefix(Ahead.birthday) != true || !memory.said.keys.contains { $0.hasPrefix(Person.prefix) } }, wanted = Set(plan.map(\.id))
        let stale = waiting.filter { !wanted.contains($0.id) && agenda.knows($0) }.map(\.id), new = plan.filter { notice in has[notice.id].map { !Self.same($0, notice) && agenda.knows($0) } ?? true }
        // The new ones first, so that he is never without; unless iOS, over its 64, would choose which to drop.
        let full = waiting.count + new.count > 64
        if full { centre.cancel(stale) }
        /// What iOS has after this.
        var there = wanted.intersection(has.keys), taken: [PlannedNotice] = [], refused: Set<String> = []
        for notice in new {
            do { try await centre.add(notice, now: now); taken.append(notice); there.insert(notice.id) } catch {
                refused.insert(notice.id)
                if let old = has[notice.id], !Self.stillTrue(old, notice) { centre.cancel([old.id]); there.remove(old.id) }
            }
        }
        if !full { centre.cancel(stale) }
        memory.remember(taken.compactMap { $0.block?.key }, now: now)
        // On what morning each date is said, for it to be said once and for two a week to be two. What iOS did not take has not been said.
        memory.say(Dictionary(plan.filter { there.contains($0.id) }.flatMap { notice in notice.saying.map { ($0, Day(notice.at, calendar)) } }, uniquingKeysWith: { a, _ in a }), from: now, calendar) { agenda.people == nil && $0.hasPrefix(Person.prefix) }
        // Also one still to come that nobody has heard of: a session covers it whole, and may end before.
        let known = memory.known, owed = agenda.blocks.filter { agenda.owes($0, now: now) }.filter { let key = BlockNotice($0).key; return before.contains(key) || wanted.contains(key) || $0.start > now && !known.contains(key) }
        memory.owe(Set(owed.map { BlockNotice($0).key }).subtracting(there).union(memory.owed.filter { !agenda.knows(BlockNotice.block(of: $0)) }))
        if !taken.isEmpty { memory.note(odd: refused) }
        if !refused.isEmpty, taken.isEmpty, plan.first.map({ !there.contains($0.id) }) == true || !refused.subtracting(there).isSubset(of: memory.odd) {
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
        old.next.map { abs($0.timeIntervalSince(new.at)) < 1 } ?? true && !old.old && old.title == new.title && old.body == new.body && old.buttons == new.buttons && old.block == new.block && old.things == new.things.map(\.id)
    }
}
extension Agenda {
    /// Begun again from nothing and without the Mac's day (`alone`), what is not here may still be so: only of what is here, or he has taken away since, can it be
    /// said that it no longer is.
    func knows(_ id: String) -> Bool { alone != true || block(id) != nil || task(id) != nil || reminders.contains { $0.id == id } || removed?.contains(id) == true }
    fileprivate func knows(_ notice: NoticeRecord) -> Bool {
        // The contacts could not be read this time: what was said of them, by itself or in a day's list, stays as it was.
        if people == nil, notice.things.contains(where: { $0.contains(Person.prefix) }) || notice.id.hasPrefix(AheadPlan.prefix + Person.prefix) { return false }
        if alone != true { return true }
        if let block = notice.block { return knows(block.id) }
        // A day's list with something in it that is not known stays as it was.
        if !notice.things.isEmpty { return notice.things.allSatisfy(knows) }
        return (tasks.map(\.id) + reminders.map(\.id) + (removed ?? [])).contains { notice.id == "vence-" + $0 || notice.id.hasPrefix($0 + "-") }
    }
}
extension PlannedNotice {
    /// Its buttons, by the name of their group.
    public var buttons: String { ahead != nil ? AheadPlan.prefix + asks : nudge != nil ? (nudge!.task == nil ? "sigue-varias" : "sigue") : alone.map { $0.moves ? "vence" : "entrega" } ?? block.map { $0.join != nil ? "reunion" : later ? "bloque" : "bloque-justo" } ?? "" }
}
