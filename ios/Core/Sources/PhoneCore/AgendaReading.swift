import Foundation
import DayDomain
import TasksDomain

public struct DayNotice: Hashable, Identifiable, Sendable {
    public var id: String, title: String, detail: String, urgent: Bool
}

extension Agenda {
    public func blocks(on day: Day, _ calendar: Calendar) -> [Block] {
        let start = day.start(calendar), end = day.end(calendar)
        return blocks.filter { $0.start < end && $0.start >= start }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
    public func task(_ id: String) -> TaskEntry? { tasks.first { $0.id == id } }
    public func block(_ id: String) -> Block? { blocks.first { $0.id == id } }
    public func running(at now: Date) -> Block? { blocks.first { [.running, .paused].contains($0.phase(at: now)) } }
    /// Not done and not waiting inside a block: if the block ends without doing it, the task is back here by itself.
    /// In the order of the Mac's list.
    public func pending(at now: Date) -> [TaskEntry] {
        let held = Set(blocks.filter { [.planned, .due, .running, .paused].contains($0.phase(at: now)) }.flatMap(\.tasks))
        let open = tasks.filter { !$0.done && !held.contains($0.id) }, byID = Dictionary(open.map { ($0.id, $0) }) { a, _ in a }
        return TaskOrder.byDay(open.map(\.item)).compactMap { byID[$0.id] }
    }
    /// «Lo primero», and why: the Mac's rule.
    public func first(now: Date, _ calendar: Calendar) -> (task: TaskEntry, why: String)? {
        guard let first = TaskSuggestion.first(in: pending(at: now).map(\.item), today: now, calendar: calendar), let task = task(first.id) else { return nil }
        return (task, first.reason)
    }
    /// The card above the hours: what has a date that day, plus birthdays up to three days ahead when it is today.
    public func notices(on day: Day, now: Date, _ calendar: Calendar) -> [DayNotice] {
        let today = Day(now, calendar)
        let dated = reminders.compactMap { r -> (Int, DayNotice)? in
            let left = r.next(from: min(day, today), calendar).days(since: day, calendar)
            guard left == 0 || (day == today && r.yearly && (1...3).contains(left)) else { return nil }
            let detail = left > 0 ? Spanish.inDays(left) : r.minutes.map(Spanish.clock(minutes:)) ?? (day == today ? "hoy" : "")
            return (r.yearly ? 1 : 0, DayNotice(id: r.id, title: r.title, detail: detail, urgent: r.yearly))
        }.sorted { $0.0 < $1.0 }.map(\.1)
        return dated + pending(at: now).filter { $0.due == day }.map {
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

/// Where a day opens, so that its upper edge cuts nothing in two.
public enum EdgeRule {
    /// A little higher than wanted if something is cut there; the same place if that is more than `most` away, or now would be out of sight.
    public static func whole(_ wanted: CGFloat, things: [(top: CGFloat, bottom: CGFloat)], most: CGFloat) -> CGFloat {
        var top = wanted
        while let cut = things.filter({ $0.top < top + 14 && $0.bottom > top + 4 }).map(\.top).min() { top = cut - 18 }
        top = max(0, top)
        return wanted - top > most ? wanted : top
    }
}

/// The level of a running block never cuts a line of text: the line steps aside.
public enum LevelText {
    /// `lines` are (top, height); `spare` is the room left under the last one. Returns how much each line moves down.
    public static func offsets(level: Double, lines: [(top: Double, height: Double)], spare: Double) -> [Double] {
        guard let hit = lines.firstIndex(where: { level > $0.top && level < $0.top + $0.height }) else { return lines.map { _ in 0 } }
        let gap = level - lines[hit].top
        // Room below: that line and the next ones go under the level. No room: only that line goes back above it.
        return lines.indices.map { gap < spare ? ($0 >= hit ? gap : 0) : ($0 == hit ? gap - lines[hit].height : 0) }
    }
}

extension TaskEntry {
    /// «github.com», «Correo».
    public var linkName: String? { link.map { TaskLink.name($0.absoluteString) } }
}
private extension TaskEntry {
    var item: TaskItem { TaskItem(id: id, origin: .reminders, originID: id, title: title, priority: priority ?? 4, due: due.map { TaskDue(date: $0.description) }, version: "") }
}
