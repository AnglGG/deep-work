import DayDomain
import Foundation

/// The block a notice speaks of, as it was then.
public struct BlockNotice: Codable, Hashable, Sendable {
    public var id: String, start: Date
    /// A meeting: its call.
    public var join: URL?
    public init(_ block: Block) { id = block.id; start = block.start; join = block.join }
    public var key: String { "bloque-\(id)@\(Int(start.timeIntervalSince1970))" }
    static func block(of key: String) -> String { String((key.lastIndex(of: "@").map { key[..<$0] } ?? key[...]).dropFirst("bloque-".count)) }
}

/// A local notification to schedule.
public struct PlannedNotice: Equatable, Sendable {
    public var id: String, title: String, body: String, at: Date
    /// The task to write down with «Sí» (a birthday's present).
    public var offer: TaskEntry?
    public var block: BlockNotice?
    /// «En 15 min» has where to put it.
    public var later = false
}

/// Birthdays (three days before and that day), due dates, and the hour of each block. Nothing else ever notifies.
public enum NoticePlan {
    /// How long the iPhone waits for a Mac that said «this one is mine»: if it died meanwhile, the notice still comes.
    public static let patience: TimeInterval = 120
    /// For a meeting, that comes a minute before it: it has not begun yet when this ends.
    public static let meetingPatience: TimeInterval = 45
    /// iOS keeps 64 at most: the closest win, whatever they are, and the last blocks give way until there are four dates. `pending`: the ids it has now; `known`: every one it has
    /// ever had. A notice whose moment went by comes only if it is still waiting, or for a meeting not begun that was never heard of.
    public static func make(_ agenda: Agenda, now: Date, _ calendar: Calendar, pending: Set<String> = [], known: Set<String> = [], limit: Int = 64) -> [PlannedNotice] {
        let today = Day(now, calendar); var all: [PlannedNotice] = []
        for r in agenda.reminders {
            let days = r.yearly ? [r.next(from: today, calendar), r.next(from: r.next(from: today, calendar).adding(1, calendar), calendar)] : [r.day]
            for day in days {
                let gift = r.person.map { TaskEntry(id: "regalo-\(r.id)-\(day.year)", title: "Comprar el regalo de \($0)", due: day) }
                let bought = gift.map { g in agenda.tasks.contains { $0.id == g.id } } ?? true
                all.append(PlannedNotice(id: "\(r.id)-\(day)-antes", title: r.person.map { "\($0) cumple en 3 días" } ?? "\(r.title), en 3 días",
                                         body: bought ? "" : "¿Apunto comprar el regalo?", at: day.adding(-3, calendar).at(minutes: 10 * 60, calendar), offer: bought ? nil : gift))
                all.append(PlannedNotice(id: "\(r.id)-\(day)", title: r.person.map { "Hoy cumple \($0)" } ?? r.title,
                                         body: r.minutes.map { "Hoy a las " + Spanish.clock(minutes: $0) } ?? "", at: day.at(minutes: 9 * 60, calendar)))
            }
        }
        for task in agenda.pending(at: now) { if let due = task.due {
            all.append(PlannedNotice(id: "vence-\(task.id)", title: task.title, body: "Es para hoy", at: due.at(minutes: 9 * 60, calendar)))
        } }
        func closest(_ list: [PlannedNotice]) -> [PlannedNotice] { list.filter { $0.at > now }.sorted { ($0.at, $0.id) < ($1.at, $1.id) } }
        let dates = closest(all), hours = closest(agenda.blocks.compactMap { notice(of: $0, in: agenda, now: now, calendar, pending, known) })
        let among = closest(dates + hours).prefix(limit).count { $0.block == nil }, days = max(among, min(4, dates.count))
        return closest(dates.prefix(days) + hours.prefix(limit - days).map { hour in
            var hour = hour, copy = agenda; hour.later = copy.postpone(hour.block!, now: hour.at, calendar); return hour
        })
    }
    /// A block of his on its hour, a meeting with a call a minute before. The rest of the calendar says nothing.
    private static func notice(of block: Block, in agenda: Agenda, now: Date, _ calendar: Calendar, _ pending: Set<String>, _ known: Set<String>) -> PlannedNotice? {
        guard block.join != nil || !block.isEvent, block.work == nil, block.end > now else { return nil }
        let own = BlockNotice(block), at = block.join == nil ? block.start : block.start.addingTimeInterval(-60)
        let mac = agenda.mac?.first { $0.block == block.id && abs($0.start.timeIntervalSince(block.start)) < 1 }
        guard mac?.given != true, at > now || pending.contains(own.key) || block.start > now && !known.contains(own.key) else { return nil }
        // Working by then: it waits for the end of that, in case nobody tells this phone that it ended before.
        let hour = max(at, block.join == nil ? agenda.working(at: now) ?? at : at)
        // Its moment gone by and nobody has given it: at once. The Mac is waited for only while there is block left: past its end nobody would speak.
        let now = max(hour, now.addingTimeInterval(1)), waited = mac.map { max(now, max(hour, $0.since ?? hour).addingTimeInterval(block.join == nil ? patience : meetingPatience)) } ?? now
        let comes = waited < block.end ? waited : now
        guard comes < block.end else { return nil }
        return PlannedNotice(id: own.key, title: block.title, body: Spanish.clock(block.start, calendar) + " – " + Spanish.clock(block.end, calendar),
                             at: comes, block: own)
    }
}

extension Agenda {
    /// Whether what a notice said is still so: the block is there at that hour, and it is time to begin it or to join.
    public func stands(_ notice: BlockNotice, now: Date) -> Bool {
        guard let block = block(notice.id), now < block.end else { return false }
        return block.join != nil ? block.join == notice.join && abs(block.start.timeIntervalSince(notice.start)) < 1 : waits(notice, now)
    }
    /// It has a notice to give and nobody has given it: here it may have been refused, or kept quiet.
    func owes(_ block: Block, now: Date) -> Bool {
        (block.join != nil || !block.isEvent) && block.work == nil && block.end > now && mac?.contains { $0.block == block.id && $0.given && abs($0.start.timeIntervalSince(block.start)) < 1 } != true
    }
    /// Nobody has begun it, moved it or taken it away, and nothing else is being measured.
    private func waits(_ notice: BlockNotice, _ now: Date) -> Bool {
        guard let block = block(notice.id), abs(block.start.timeIntervalSince(notice.start)) < 1 else { return false }
        return !block.isEvent && block.work == nil && working(at: now) == nil
    }
    /// Until when he measures if nothing changes, here or in a session of the Mac without a block. A pause is not working.
    fileprivate func working(at now: Date) -> Date? {
        [running(at: now).flatMap { $0.openPause == nil ? $0.end : nil }, macWorksUntil].compactMap { $0 }.filter { $0 > now }.max()
    }
    /// «Empezar», perhaps pressed late: its hour gone by it begins now, as from the day; begun, moved or gone since, or of another day, it is left as it is.
    public mutating func start(_ notice: BlockNotice, now: Date, _ calendar: Calendar) {
        settle(now: now, calendar)
        if waits(notice, now), Day(notice.start, calendar) == Day(now, calendar) { start(notice.id, now: now, calendar) }
    }
    /// «En 15 min». False, and nothing changes: it no longer waits, it fits nowhere, or another block would be left under it for want of room, that nobody would see from here.
    @discardableResult public mutating func postpone(_ notice: BlockNotice, now: Date, _ calendar: Calendar) -> Bool {
        settle(now: now, calendar)
        var copy = self
        guard waits(notice, now), Day(notice.start, calendar) == Day(now, calendar), copy.move(notice.id, to: DayPush.later(than: notice.start, now: now), now: now, calendar) != nil,
              !copy.blocks.contains(where: { now in !now.isEvent && copy.overlaps(now) && block(now.id).map { !overlaps($0) } ?? true }) else { return false }
        self = copy; return true
    }
}
