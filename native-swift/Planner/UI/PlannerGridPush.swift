import AppKit
import QuartzCore

/// «Mover o estirar empuja» (`DayPush`): own planned blocks step aside; meetings, someone else's events and worked time
/// never move, nor does a block with guests, that Google would write to. The arrangement is computed at every step of the drag, so what is seen is what will be written.
extension PlannerGrid {
    /// What moving (or stretching) block `id` does to its day. nil: it fits nowhere. A block of the past, or one taken
    /// to a past day, only corrects what is written there: it pushes nothing.
    func arrange(_ id: String, start: Date, end: Date, resizing: Bool) -> PlannerRearrangement? {
        let alone = PlannerRearrangement(block: .init(id: id, start: start, end: end))
        guard let item = state.items.first(where: { $0.id == id }), let day = geometry.dayIndex(start) else { return alone }
        let now = state.calendar.dateInterval(of: .minute, for: state.now)?.start ?? state.now, dayEnd = geometry.dayEnd(day)
        guard dayEnd > now, resizing ? end > now : item.start >= now || start >= now else { return alone }
        let slots = Self.slots(state.items, moving: id, from: geometry.days[day], to: dayEnd, resizing: resizing, editable: fieldsChange)
        let from = max(now, geometry.days[day])
        let plan = resizing ? DayPush.resize(id, to: end, in: slots, now: from, dayEnd: dayEnd) : DayPush.move(id, to: start, in: slots, now: from, dayEnd: dayEnd)
        return plan.map { PlannerRearrangement($0, moving: id, was: slots) }
    }
    /// The day as `DayPush` reads it. Fixed: whatever Ángel cannot move, what was worked, and blocks that already share
    /// their hours with something else on purpose (moving a third one never separates them).
    static func slots(_ items: [PlannerItem], moving id: String, from: Date, to: Date, resizing: Bool, clashes: Bool = false,
                      editable: (PlannerItem) -> Bool) -> [DaySlot] {
        let day = items.filter { $0.id == id || $0.start < to && $0.occupiedEnd > from }
        func meets(_ a: PlannerItem, _ b: PlannerItem) -> Bool { a.id != b.id && a.start < b.occupiedEnd && b.start < a.occupiedEnd }
        guard let moved = items.first(where: { $0.id == id }) else { return [] }
        return day.compactMap { item in
            if item.id == id { return DaySlot(id: id, start: item.start, end: item.end) }
            // What already overlaps the block being stretched is no wall for it.
            if resizing, meets(item, moved) { return nil }
            let free = item.kind == .block && item.editable && !item.guests && !item.active && item.session == nil && editable(item)
                && (clashes && item.clash || !day.contains { $0.id != id && $0.kind != .session && meets($0, item) })
            return DaySlot(id: item.id, start: item.start, end: item.occupiedEnd, fixed: !free)
        }
    }
    /// The change is on screen at once; the caller writes it and confirms or corrects it with the next state.
    func commit(_ change: PlannerRearrangement) {
        for move in [change.block] + change.pushed {
            guard let index = state.items.firstIndex(where: { $0.id == move.id }) else { continue }
            state.items[index].start = move.start; state.items[index].end = move.end; state.items[index].clash = false
        }
        relayout(); window?.displayIfNeeded(); CATransaction.flush()
        if change.pushed.isEmpty, change.overflow.isEmpty { onChangeBlock(change.block.id, change.block.start, change.block.end) }
        else { onRearrange(change) }
    }
}

extension PlannerRearrangement {
    init(_ plan: DayArrangement, moving id: String, was: [DaySlot]) {
        let new = Dictionary(plan.slots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let block = new[id] ?? was.first { $0.id == id }!
        self.init(block: .init(id: id, start: block.start, end: block.end),
                  pushed: plan.pushed.compactMap { new[$0] }.map { Move(id: $0.id, start: $0.start, end: $0.end) }, overflow: plan.overflow)
    }
}

extension PlannerState {
    /// The day around `date` pushed by `DayPush` as if block `id` ended at `end` (nil: from where it is, so it only jumps
    /// off what landed on it), or moved to `start`. For «+15 min», a session past its end, «Reajustar» and «En 15 min», which no drag starts.
    public func pushed(_ id: String, end: Date? = nil, to start: Date? = nil) -> PlannerRearrangement? {
        guard let item = items.first(where: { $0.id == id }) else { return nil }
        let day = calendar.startOfDay(for: item.start)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        // The running block grows over one whose hour came but nobody began: that one still steps aside.
        let from = end == nil ? max(day, calendar.dateInterval(of: .minute, for: now)?.start ?? now) : item.start
        let slots = PlannerGrid.slots(items, moving: id, from: day, to: dayEnd, resizing: end != nil, clashes: end == nil && start == nil, editable: { _ in true })
        let plan = end.map { DayPush.resize(id, to: $0, in: slots, now: from, dayEnd: dayEnd) } ?? DayPush.move(id, to: start ?? item.start, in: slots, now: from, dayEnd: dayEnd)
        return plan.map { PlannerRearrangement($0, moving: id, was: slots) }
    }
}
