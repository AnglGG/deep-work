import Foundation
import DayDomain
import TasksDomain

public struct DayNotice: Hashable, Identifiable, Sendable {
    public var id: String, title: String, detail: String, urgent: Bool
    /// One of his plans: what is inside it, done or not, is under it.
    public var plan = false
}

extension Agenda {
    public func blocks(on day: Day, _ calendar: Calendar) -> [Block] {
        let start = day.start(calendar), end = day.end(calendar)
        return blocks.filter { $0.start < end && $0.start >= start }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
    public func task(_ id: String) -> TaskEntry? { tasks.first { $0.id == id } }
    public func block(_ id: String) -> Block? { blocks.first { $0.id == id } }
    public func running(at now: Date) -> Block? { blocks.first { [.running, .paused].contains($0.phase(at: now)) } }
    /// Nobody's that wait to be done, or the Backlog's, by priority as his.
    public func nobodys(backlog: Bool) -> [FreeTask] {
        let list = (free ?? []).filter { $0.backlog == backlog }, byID = Dictionary(list.map { ($0.id, $0) }) { a, _ in a }
        return TaskOrder.byPriority(list.map(\.task.item)).compactMap { byID[$0.id] }
    }
    /// Every open task, in the order of the Mac's list: putting a task in a block never removes it from the list until done.
    public func pending(at now: Date) -> [TaskEntry] {
        let open = tasks.filter { !$0.done }, byID = Dictionary(open.map { ($0.id, $0) }) { a, _ in a }
        return TaskOrder.byPriority(open.map(\.item)).compactMap { byID[$0.id] }
    }
    /// Where a task stands: what is in the block under way is being done, whoever began it; the rest, as the Mac said, but a day that has come is for now.
    public func bucket(_ task: TaskEntry, at now: Date, _ calendar: Calendar) -> TaskBucket {
        if let block = running(at: now), !block.isEvent, block.tasks.contains(task.id) { return .doing }
        let today = Day(now, calendar), own = task.bucket == .dated ? nil : task.bucket
        return own ?? TaskBucket.of(task.item, plan: plan(of: task.id)?.day.description, today: today.description)
    }
    /// The open tasks of each place, each in the order of the Mac; in «En curso», the one of the block under way first.
    public func board(at now: Date, _ calendar: Calendar) -> [TaskBucket: [TaskEntry]] {
        var board = Dictionary(grouping: pending(at: now)) { bucket($0, at: now, calendar) }
        if let block = running(at: now), !block.isEvent, let doing = board[.doing] { board[.doing] = doing.filter { block.tasks.contains($0.id) } + doing.filter { !block.tasks.contains($0.id) } }
        return board
    }
    /// «Lo primero», and why: the Mac's rule (skips tasks already placed in a block).
    public func first(now: Date, _ calendar: Calendar) -> (task: TaskEntry, why: String)? {
        let held = Set(blocks.filter { [.planned, .due, .running, .paused].contains($0.phase(at: now)) }.flatMap(\.tasks))
        guard let first = TaskSuggestion.first(in: pending(at: now).map(\.item), today: now, calendar: calendar, excluding: held), let task = task(first.id) else { return nil }
        return (task, first.reason)
    }
    /// The card above the hours: what has a date that day, plus birthdays up to three days ahead when it is today.
    public func notices(on day: Day, now: Date, _ calendar: Calendar) -> [DayNotice] {
        let today = Day(now, calendar)
        let own = plans(from: min(day, today)).filter { $0.takes(day) }.map { DayNotice(id: $0.id, title: $0.title, detail: $0.until == nil ? "" : "hasta el \(Spanish.weekday($0.last, calendar)) \($0.last.day)", urgent: false, plan: true) }
        let dated = reminders.compactMap { r -> (Int, DayNotice)? in
            guard !r.isPlan else { return nil }
            let left = r.next(from: min(day, today), calendar).days(since: day, calendar)
            guard left == 0 || (day == today && r.yearly && (1...3).contains(left)) else { return nil }
            let detail = left > 0 ? Spanish.inDays(left) : r.minutes.map(Spanish.clock(minutes:)) ?? (day == today ? "hoy" : "")
            return (r.yearly ? 1 : 0, DayNotice(id: r.id, title: r.title, detail: detail, urgent: r.yearly))
        }.sorted { $0.0 < $1.0 }.map(\.1)
        // What is inside one of those is already under it.
        let inside = Set(own.compactMap { plan($0.id)?.tasks }.flatMap { $0 })
        return own + dated + pending(at: now).filter { $0.due == day && !inside.contains($0.id) }.map {
            DayNotice(id: $0.id, title: $0.title, detail: day == today ? "para hoy" : "", urgent: false)
        }
    }
    public func upcoming(from today: Day, _ calendar: Calendar) -> [(reminder: Reminder, day: Day)] {
        reminders.map { ($0, $0.next(from: today, calendar)) }.sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }
    }
    /// The clock the push rules see that day: nothing is in the past on a future day.
    public static func clock(on day: Day, now: Date, _ calendar: Calendar) -> Date { max(now, day.start(calendar)) }

    public func slots(on day: Day, now: Date, _ calendar: Calendar) -> [DaySlot] {
        blocks(on: day, calendar).map {
            DaySlot(id: $0.id, start: $0.start, end: $0.projectedEnd(at: now), fixed: $0.isEvent || $0.phase(at: now) == .done)
        }
    }
    /// Gaps of half an hour or more still ahead, until midnight. A past day has none.
    public func gaps(on day: Day, now: Date, _ calendar: Calendar) -> [DateInterval] {
        let today = Day(now, calendar)
        guard day >= today else { return [] }
        let from = day == today ? max(Self.nextQuarter(now, calendar), day.at(minutes: 8 * 60, calendar)) : day.at(minutes: 9 * 60, calendar)
        let to = day.end(calendar)
        return from < to ? DayGaps.free(in: slots(on: day, now: now, calendar), from: from, to: to) : []
    }
    /// It had tasks and none is left: there is nothing to take to another hour.
    public func allDone(_ block: Block) -> Bool { let own = block.tasks.compactMap(task); return !own.isEmpty && own.allSatisfy(\.done) }
    /// Where a past block nobody did can go: the Mac's rule. nil: no room today or tomorrow, all done, or a call. `keeping`: the hour already offered, while it holds.
    public func later(_ block: Block, keeping: Date? = nil, now: Date, _ calendar: Calendar) -> Date? {
        guard block.phase(at: now) == .missed, block.join == nil, !allDone(block) else { return nil }
        return DayGaps.later(DaySlot(id: block.id, start: block.start, end: block.end), now: now, keeping: keeping, calendar) { _ in
            blocks.map { DaySlot(id: $0.id, start: $0.start, end: $0.projectedEnd(at: now)) }
        }
    }
    /// «Mañana a la misma hora», for a block of today or before. Where it would land: after a meeting that is there, never on it. nil: not for this
    /// block, no room tomorrow, or «Mover a mañana» is already offered: two ways to tomorrow, to different hours, were not told apart.
    public func tomorrow(_ block: Block, now: Date, _ calendar: Calendar) -> (same: Date, lands: Date)? {
        let today = Day(now, calendar), day = Day(block.start, calendar)
        guard day <= today, [.planned, .due, .missed].contains(block.phase(at: now)), !allDone(block) else { return nil }
        if let to = later(block, now: now, calendar), Day(to, calendar) != today { return nil }
        let minutes = calendar.dateComponents([.hour, .minute], from: block.start), same = today.adding(1, calendar).at(minutes: minutes.hour! * 60 + minutes.minute!, calendar)
        var copy = self
        guard copy.move(block.id, to: same, now: now, calendar) != nil, let lands = copy.block(block.id)?.start else { return nil }
        return (same, lands)
    }
    public static func nextQuarter(_ date: Date, _ calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date), step = 900.0
        return start.addingTimeInterval((date.timeIntervalSince(start) / step).rounded(.up) * step)
    }
    /// Already written down: open tasks and what is ahead whose title contains this one.
    public func similar(to title: String, link: URL? = nil, now: Date, limit: Int = 2) -> [String] {
        let wanted = Spanish.fold(title)
        if let same = tasks.first(where: { !$0.done && link != nil && $0.link == link }) { return [same.title] }
        guard wanted.count > 3 else { return [] }
        let all = tasks.filter { !$0.done }.map(\.title) + blocks.filter { $0.end > now }.map(\.title) + reminders.map(\.title)
        var seen = Set<String>()
        return Array(all.filter { Spanish.fold($0).contains(wanted) && seen.insert(Spanish.fold($0)).inserted }.prefix(limit))
    }
    /// What a change pushed, by its name: «Llamar al gestor pasa a las 18:00, y 2 más», or what it came over and had no room. nil: nothing else changed.
    public func pushed(since old: Agenda, by id: String, _ calendar: Calendar) -> String? {
        let all = old.blocks.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.compactMap { was -> String? in
            guard !was.isEvent, was.id != id else { return nil }
            guard let now = block(was.id) else { return nil }
            if now.start != was.start { return "\(was.title) pasa a las \(Spanish.clock(now.start, calendar))" }
            return overlaps(now) && !old.overlaps(now) ? "\(was.title) no cabe y se queda a las \(Spanish.clock(now.start, calendar))" : nil
        }
        return all.first.map { $0 + (all.count > 1 ? ", y \(all.count - 1) más" : "") }
    }
    /// What is said of a block taken to another day: which one, and whom it pushes there. nil: it is still in its day.
    public func taken(_ id: String, since old: Agenda, now: Date, _ calendar: Calendar) -> String? {
        guard let was = old.block(id), let block = block(id), Day(was.start, calendar) != Day(block.start, calendar) else { return nil }
        let when = Spanish.when(Day(block.start, calendar), today: Day(now, calendar), calendar).capitalizedFirst + " a las " + Spanish.clock(block.start, calendar)
        return when + (pushed(since: old, by: id, calendar).map { ". " + $0 } ?? ", " + block.title)
    }
    /// Another of his shares its hours.
    func overlaps(_ block: Block) -> Bool { blocks.contains { !$0.isEvent && $0.id != block.id && $0.start < block.end && $0.end > block.start } }
    /// The steps of a block that nobody named, so that it says what it is for.
    public func subtitle(of block: Block) -> String {
        let own = block.tasks.compactMap(task)
        if own.count == 1, let task = own.first, task.title != block.title { return task.title }
        return own.count > 1 ? own.map(\.title).joined(separator: ", ") : block.project
    }
    public var projects: [String] {
        var seen = Set<String>()
        return (tasks.map(\.project) + blocks.map(\.project)).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

/// Side by side when two things share an hour (other people's calendars do that).
public enum DayColumns {
    public struct Place: Equatable, Sendable {
        public var column: Int, of: Int
        public init(column: Int, of: Int) { self.column = column; self.of = of }
    }
    public static func assign(_ slots: [DaySlot]) -> [String: Place] {
        var result: [String: Place] = [:], cluster: [(String, Int)] = [], ends: [Date] = [], limit = Date.distantPast
        func close() { for (id, column) in cluster { result[id] = Place(column: column, of: ends.count) }; cluster = []; ends = [] }
        for slot in slots.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            if slot.start >= limit { close() }
            let column = ends.firstIndex { $0 <= slot.start } ?? ends.count
            if column == ends.count { ends.append(slot.end) } else { ends[column] = slot.end }
            cluster.append((slot.id, column)); limit = max(limit, slot.end)
        }
        close(); return result
    }
}

/// How tall an hour is drawn. A day with short blocks gives them room to be read and touched: the day is scrolled anyway.
public enum HourScale {
    public static let usual: CGFloat = 62, tallest: CGFloat = 108
    /// Under this a block asks for taller hours: its title and its hours would touch its edges.
    public static let short: TimeInterval = 3240
    /// `lengths` in seconds. Fifty-six points are two lines with air; a quarter of an hour is one line, as tall as it lasts.
    public static func points(for lengths: [TimeInterval]) -> CGFloat {
        guard let shortest = lengths.filter({ $0 >= 600 }).min(), shortest < short else { return usual }
        return min(tallest, max(usual, 56 / (shortest / 3600)))
    }
}

/// How much further than it is drawn a low block is touched: into the free room over and under it, never over another one.
public enum TouchRoom {
    public static func free(_ own: ClosedRange<CGFloat>, among others: [ClosedRange<CGFloat>]) -> (up: CGFloat, down: CGFloat) {
        (others.filter { $0.lowerBound < own.lowerBound }.map { max(0, own.lowerBound - $0.upperBound) }.min() ?? .infinity,
         others.filter { $0.lowerBound >= own.lowerBound }.map { max(0, $0.lowerBound - own.upperBound) }.min() ?? .infinity)
    }
}

/// Where a day opens, so that its upper edge cuts nothing in two.
public enum EdgeRule {
    /// A little higher than wanted if something is cut there; the same place if that is more than `most` away, or now would be out of sight.
    public static func whole(_ wanted: CGFloat, things: [(top: CGFloat, bottom: CGFloat)], most: CGFloat) -> CGFloat {
        var top = wanted
        while let cut = things.filter({ $0.top < top + 14 && $0.bottom > top + 4 }).map(\.top).min() { top = cut - 18 }
        top = max(0, top)
        let found = wanted - top > most ? wanted : top
        // A hair of what ended just before is worse than nothing of it.
        let hair = things.map(\.bottom).filter { $0 > found && $0 <= found + 5 }.max() ?? found
        return things.contains { $0.top < hair + 4 && $0.bottom > hair + 4 && $0.top >= found } ? found : hair
    }
}

/// The level of a running block never cuts a line of text: the lines step aside, and where they cannot, the level gives way by the least.
public enum LevelText {
    /// Lines one under another, each (top, height), and the room they have from the top of the block.
    public struct Column: Sendable {
        public var lines: [(top: Double, height: Double)], room: Double
        public init(_ lines: [(top: Double, height: Double)], room: Double) { self.lines = lines; self.room = room }
    }
    /// Whether the place at the top, `head` tall, is of its colour: only once the time gone by takes all of it. Colour never says more than what was worked.
    public static func fills(head: Double, level: Double) -> Bool { level >= head }
    /// The most the level gives way. Past that, the two inks are read through it.
    public static let most = 14.0
    /// Where the level is drawn, and how much each line of each column moves.
    public static func settle(level: Double, _ columns: [Column]) -> (level: Double, offsets: [[Double]]) {
        for step in stride(from: 0, through: most, by: 0.5) {
            for tried in step == 0 ? [level] : [level - step, level + step] {
                let all = columns.map { offsets(level: tried, $0) }
                if !all.contains(where: { $0 == nil }) { return (tried, all.map { $0! }) }
            }
        }
        return (level, columns.map { $0.lines.map { _ in 0 } })
    }
    /// The first lines over the level and the rest under it, each group pushed only as far as it takes; nil if they do not fit.
    private static func offsets(level: Double, _ column: Column) -> [Double]? {
        let lines = column.lines, edge = 2.0
        var best: [Double]?, least = Double.infinity
        for above in 0...lines.count {
            var tops = lines.map(\.top), limit = level
            for i in (0..<above).reversed() { tops[i] = min(tops[i], limit - lines[i].height); limit = tops[i] }
            guard above == 0 || tops[0] >= min(edge, lines[0].top) else { continue }
            limit = level
            for i in above..<lines.count { tops[i] = max(tops[i], limit); limit = tops[i] + lines[i].height }
            guard above == lines.count || limit <= max(column.room - edge, lines[lines.count - 1].top + lines[lines.count - 1].height) else { continue }
            let moved = zip(tops, lines).map { $0 - $1.top }, cost = moved.reduce(0) { $0 + abs($1) }
            if cost < least { best = moved; least = cost }
        }
        return best
    }
}

extension TaskEntry {
    /// «github.com», «Correo».
    public var linkName: String? { link.map { TaskLink.name($0.absoluteString) } }
}
private extension TaskEntry {
    var item: TaskItem { TaskItem(id: id, origin: .reminders, originID: id, title: title, priority: priority ?? 4, due: due.map { TaskDue(date: $0.description) }, version: "") }
}
