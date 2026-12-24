import Foundation

/// One thing that takes time in the day.
public struct DaySlot: Equatable, Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var start: Date
    public var end: Date
    /// A meeting, an event of others or time already worked: nothing moves it.
    public var fixed: Bool
    public init(id: String, start: Date, end: Date, fixed: Bool = false) { self.id = id; self.start = start; self.end = end; self.fixed = fixed }
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

public struct DayArrangement: Equatable, Sendable {
    /// Every slot that stays in the day, in the order given.
    public var slots: [DaySlot]
    /// Ids that no longer fit before the day's end: they stay at their hour, under what came over them, and it is said. Nobody takes a block out of the
    /// calendar but Ángel.
    public var overflow: [String]
    /// Ids of other slots whose hour changed.
    public var pushed: [String]
}

/// Moving or stretching a block pushes the ones after it; fixed slots never move.
public enum DayPush {
    /// Moves `id` to `start` (never before `now`), jumping over fixed slots. nil: unknown, fixed, or it fits nowhere.
    public static func move(_ id: String, to start: Date, in slots: [DaySlot], now: Date, dayEnd: Date) -> DayArrangement? {
        guard let slot = slots.first(where: { $0.id == id }), !slot.fixed else { return nil }
        let rest = slots.filter { $0.id != id }, still = rest.filter { isStill($0, now) }
        let place = firstFit(from: max(start, now), lasting: slot.duration, avoiding: still)
        guard place.addingTimeInterval(slot.duration) <= dayEnd else { return nil }
        return arrange(DaySlot(id: id, start: place, end: place.addingTimeInterval(slot.duration)), slots, still, dayEnd)
    }
    /// Changes when `id` ends (also the block in progress). It stops at the next fixed slot. nil: unknown or fixed.
    public static func resize(_ id: String, to end: Date, in slots: [DaySlot], now: Date, dayEnd: Date, minimum: TimeInterval = 15 * 60) -> DayArrangement? {
        guard let slot = slots.first(where: { $0.id == id }), !slot.fixed else { return nil }
        let still = slots.filter { $0.id != id && isStill($0, now) }
        let wall = still.filter { $0.start >= slot.start && $0.end > slot.start }.map(\.start).min() ?? dayEnd
        let new = min(max(end, slot.start.addingTimeInterval(minimum)), wall, dayEnd)
        return arrange(DaySlot(id: id, start: slot.start, end: new), slots, still, dayEnd)
    }
    /// «En 15 min»: after its hour, or after now if it has gone by, on a five-minute mark.
    public static func later(than start: Date, now: Date) -> Date {
        max(start.addingTimeInterval(900), Date(timeIntervalSince1970: ((now.timeIntervalSince1970 + 900) / 300).rounded() * 300))
    }
    static func isStill(_ slot: DaySlot, _ now: Date) -> Bool { slot.fixed || slot.start <= now }
    static func firstFit(from: Date, lasting: TimeInterval, avoiding: [DaySlot]) -> Date {
        var place = from
        while let hit = avoiding.first(where: { place < $0.end && place.addingTimeInterval(lasting) > $0.start }) { place = hit.end }
        return place
    }
    private static func arrange(_ moved: DaySlot, _ slots: [DaySlot], _ still: [DaySlot], _ dayEnd: Date) -> DayArrangement {
        var placed = still + [moved], result = [moved.id: moved], overflow: [String] = [], pushed: [String] = []
        for slot in still { result[slot.id] = slot }
        for slot in slots.filter({ result[$0.id] == nil }).sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            let place = firstFit(from: slot.start, lasting: slot.duration, avoiding: placed)
            // Only what has to move may not fit. One that already went on past midnight never fits whole: it steps aside while it begins this day.
            guard place == slot.start || place.addingTimeInterval(slot.duration) <= dayEnd || slot.end > dayEnd && place < dayEnd else { overflow.append(slot.id); placed.append(slot); result[slot.id] = slot; continue }
            if place != slot.start { pushed.append(slot.id) }
            let new = DaySlot(id: slot.id, start: place, end: place.addingTimeInterval(slot.duration)); placed.append(new); result[slot.id] = new
        }
        return DayArrangement(slots: slots.compactMap { result[$0.id] }, overflow: overflow, pushed: pushed)
    }
}

/// Free time: «1 h libre», and where a tapped task lands in «¿Qué haces a las 13:00?».
public enum DayGaps {
    public static func free(in slots: [DaySlot], from: Date, to: Date, minimum: TimeInterval = 30 * 60) -> [DateInterval] {
        var gaps: [DateInterval] = [], cursor = from
        for slot in slots.sorted(by: { $0.start < $1.start }) where slot.end > from && slot.start < to {
            if slot.start.timeIntervalSince(cursor) >= minimum { gaps.append(DateInterval(start: cursor, end: slot.start)) }
            cursor = max(cursor, slot.end)
        }
        if to.timeIntervalSince(cursor) >= minimum { gaps.append(DateInterval(start: cursor, end: to)) }
        return gaps
    }
    /// Where the next task goes at or after `after`: one hour, or the gap's length if shorter.
    public static func place(in gaps: [DateInterval], after: Date, lasting: TimeInterval = 3600, minimum: TimeInterval = 30 * 60) -> DateInterval? {
        for gap in gaps {
            let start = max(gap.start, after)
            if gap.end.timeIntervalSince(start) >= minimum { return DateInterval(start: start, end: min(gap.end, start.addingTimeInterval(lasting))) }
        }
        return nil
    }
    /// Where a past block nobody did can go, whole and on a quarter of an hour: the first free time of today from now on;
    /// else, of tomorrow from its own hour. nil: neither has it. `slots` gives what takes time in a day (nil: not known yet).
    /// `keeping`: the hour already offered, which stays the answer while it still holds.
    public static func later(_ block: DaySlot, now: Date, keeping: Date? = nil, _ calendar: Calendar, slots: (DateInterval) -> [DaySlot]?) -> Date? {
        let minute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60), today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        // Asked of every past block at each drawing: setting an hour is what costs, so each one only when it is needed.
        func opens() -> Date? { calendar.component(.hour, from: now) >= 8 ? minute : calendar.date(bySettingHour: 8, minute: 0, second: 0, of: today) }
        func next() -> (DateInterval, Date)? {
            let hour = calendar.dateComponents([.hour, .minute], from: block.start)
            guard let end = calendar.date(byAdding: .day, value: 1, to: tomorrow),
                  let same = calendar.date(bySettingHour: hour.hour ?? 0, minute: hour.minute ?? 0, second: 0, of: tomorrow) else { return nil }
            return (DateInterval(start: tomorrow, end: end), same)
        }
        for step in 0..<2 {
            guard let (day, from) = step == 0 ? opens().map({ (DateInterval(start: today, end: tomorrow), $0) }) : next() else { return nil }
            guard from < day.end else { continue }
            guard let busy = slots(day)?.filter({ $0.id != block.id }) else { return nil }
            let gaps = free(in: busy, from: from, to: day.end, minimum: block.duration)
            func fits(_ start: Date) -> Bool { gaps.contains { $0.start <= start && start.addingTimeInterval(block.duration) <= $0.end } }
            if let keeping, day.start <= keeping, keeping < day.end { return fits(keeping) ? keeping : later(block, now: now, calendar, slots: slots) }
            let quarters = gaps.map { Date(timeIntervalSince1970: ($0.start.timeIntervalSince1970 / 900).rounded(.up) * 900) }
            if keeping == nil, let first = quarters.first(where: fits) { return first }
        }
        return keeping == nil ? nil : later(block, now: now, calendar, slots: slots)
    }
}
