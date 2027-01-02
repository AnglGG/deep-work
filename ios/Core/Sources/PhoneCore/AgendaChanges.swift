import Foundation
import TasksDomain
import DayDomain

/// Every change the phone can make. Pure: the clock and the calendar come from outside.
extension Agenda {
    @discardableResult public mutating func correctTime(_ id: String, _ part: WorkStretch, start: Date, end: Date?, now: Date) -> Bool {
        guard let i = index(id), var work = blocks[i].work, var parts = work.stretches,
              let j = parts.firstIndex(of: part), (part.end == nil) == (end == nil),
              start < (end ?? now), (end ?? now) <= now,
              j == 0 || (parts[j-1].end ?? now) <= start,
              j+1 == parts.count || (end ?? now) <= parts[j+1].start else { return false }
        let delta = (end ?? now).timeIntervalSince(part.end ?? now) - start.timeIntervalSince(part.start)
        parts[j].start = start; parts[j].end = end
        work.stretches = parts
        if j == 0 { work.start = start }
        if let counted = work.counted { work.counted = max(0, counted + delta) }
        let stopped = blocks[i].openPause?.start
        for k in work.pauses.indices {
            if let resume = work.pauses[k].end, abs(resume.timeIntervalSince(part.start)) < 1 { work.pauses[k].end = start }
            if let old = part.end, let end, abs(work.pauses[k].start.timeIntervalSince(old)) < 1 { work.pauses[k].start = end }
        }
        if work.end == nil {
            let drift = stopped.flatMap { old in work.pauses.last?.start.timeIntervalSince(old) } ?? 0
            blocks[i].end = blocks[i].end.addingTimeInterval(drift - delta)
        } else if j == parts.count - 1, let end {
            work.end = end; blocks[i].end = end
        }
        blocks[i].work = work
        return true
    }

    public mutating func describePause(_ id: String, start: Date, name: String, register: Bool) {
        guard let i = index(id), let j = blocks[i].work?.pauses.firstIndex(where: { $0.start == start }) else { return }
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        blocks[i].work?.pauses[j].name = title.isEmpty ? nil : title
        blocks[i].work?.pauses[j].register = register ? true : nil
    }

    private func index(_ id: String) -> Int? { blocks.firstIndex { $0.id == id } }

    // MARK: Moving

    /// Moves a block and pushes the next ones. Returns how many others moved, or nil if it fits nowhere.
    @discardableResult
    public mutating func move(_ id: String, to start: Date, now: Date, _ calendar: Calendar) -> Int? {
        let day = Day(start, calendar), clock = Self.clock(on: day, now: now, calendar)
        guard let block = block(id), !block.isEvent, block.work == nil else { return nil }
        var slots = slots(on: day, now: now, calendar)
        if !slots.contains(where: { $0.id == id }) { slots.append(DaySlot(id: id, start: block.start, end: block.end)) }
        let from = day == Day(now, calendar) ? max(start, Self.nextQuarter(now, calendar)) : start
        guard let plan = DayPush.move(id, to: from, in: slots, now: clock, dayEnd: day.end(calendar)) else { return nil }
        carry(block, to: day, calendar)
        return apply(plan, day)
    }
    /// What was due the day a block leaves goes with it, hour and all, as on the Mac.
    private mutating func carry(_ block: Block, to day: Day, _ calendar: Calendar) {
        let was = Day(block.start, calendar)
        for i in tasks.indices where block.tasks.contains(tasks[i].id) && !tasks[i].done && tasks[i].repeats != true && tasks[i].due == was { tasks[i].due = day }
    }
    /// A past block nobody did, to the hour its button said and only there: it pushes nobody. False: taken meanwhile.
    @discardableResult
    public mutating func moveLater(_ id: String, to start: Date, now: Date, _ calendar: Calendar) -> Bool {
        guard let i = index(id), later(blocks[i], keeping: start, now: now, calendar) == start else { return false }
        let length = blocks[i].end.timeIntervalSince(blocks[i].start)
        carry(blocks[i], to: Day(start, calendar), calendar)
        blocks[i].start = start; blocks[i].end = start.addingTimeInterval(length)
        return true
    }
    /// Changes when a block ends, also the one in progress.
    @discardableResult
    public mutating func resize(_ id: String, to end: Date, now: Date, _ calendar: Calendar) -> Int? {
        guard let block = block(id), !block.isEvent, block.phase(at: now) != .done else { return nil }
        let day = Day(block.start, calendar), clock = Self.clock(on: day, now: now, calendar)
        let least = block.work == nil ? end : max(end, now.addingTimeInterval(300))
        guard let plan = DayPush.resize(id, to: least, in: slots(on: day, now: now, calendar), now: clock, dayEnd: day.end(calendar)) else { return nil }
        // A meeting it already goes over would end it back there, with the time worked since: it goes on over it.
        if block.work != nil, block.openPause == nil, let i = index(id), let end = plan.slots.first(where: { $0.id == id })?.end, end < now.addingTimeInterval(300) {
            blocks[i].end = max(min(least, day.end(calendar)), now.addingTimeInterval(300)); return 0
        }
        return apply(plan, day)
    }
    /// Blocks changed besides `id`; what no longer fits stays at its hour.
    private mutating func apply(_ plan: DayArrangement, _ day: Day) -> Int {
        for slot in plan.slots {
            guard let i = index(slot.id), !blocks[i].isEvent, blocks[i].work?.end == nil else { continue }
            if blocks[i].openPause == nil { blocks[i].end = slot.end }
            blocks[i].start = slot.start
        }
        return plan.pushed.count
    }
    /// Takes a block out of the day; nothing is lost: its open tasks are in the list, and without any it stays as one.
    public mutating func sendToList(_ id: String, due: Day?) {
        guard let i = index(id), !blocks[i].isEvent else { return }
        note(removed: id)
        let block = blocks.remove(at: i), own = block.tasks.compactMap(task), named = !own.contains { $0.title == block.title }
        if named, (own.isEmpty || block.title != name(for: own)), !own.contains(where: { !$0.done }) {
            tasks.insert(TaskEntry(id: "t-" + block.id, title: block.title, project: block.project, due: due), at: 0)
        }
        if let due { date(block.tasks, due) }
    }
    private static let unnamed = "Bloque de trabajo"
    private mutating func date(_ ids: [String], _ day: Day) {
        for i in tasks.indices where ids.contains(tasks[i].id) && !tasks[i].done && tasks[i].repeats != true && (tasks[i].due.map { $0 > day } ?? true) { tasks[i].due = day }
    }
    public mutating func removeBlock(_ id: String) { if block(id)?.isEvent == false { note(removed: id); blocks.removeAll { $0.id == id } } }

    // MARK: Measuring

    /// Closes what ended by itself. Call it with every change, so the file never keeps an open past block of this phone. One of the Mac is seen as
    /// ended and is not: said here, the Mac would end it and take away what he has worked since.
    public mutating func settle(now: Date, _ calendar: Calendar) {
        for i in blocks.indices where blocks[i].work != nil && blocks[i].work!.end == nil {
            if let pause = blocks[i].openPause {
                // Paused and forgotten until another day: it ended when it was paused.
                if Day(pause.start, calendar) < Day(now, calendar) { close(i, at: pause.start) }
            } else if now >= blocks[i].end, blocks[i].work!.onMac != true { blocks[i].work!.end = blocks[i].end }
        }
    }
    private mutating func close(_ i: Int, at date: Date) {
        if blocks[i].openPause != nil { blocks[i].work!.pauses.removeLast() }
        blocks[i].work!.end = date; blocks[i].end = date
    }
    /// Starts measuring now; whatever was running ends here. Its length is kept, or its end if it was its hour.
    public mutating func start(_ id: String, now: Date, _ calendar: Calendar) {
        settle(now: now, calendar)
        guard let i = index(id), !blocks[i].isEvent, blocks[i].work == nil else { return }
        if let other = running(at: now), let j = index(other.id) { close(j, at: other.openPause?.start ?? now) }
        // On the Mac and past its time: it ends now, that he goes on to something else.
        for j in blocks.indices where j != i && blocks[j].work?.onMac == true && blocks[j].work!.end == nil {
            // What is known of it, until the Mac says how long it was.
            let counted = blocks[j].workedTime(at: now); close(j, at: blocks[j].openPause?.start ?? now); blocks[j].work!.counted = counted
        }
        let block = blocks[i], left = block.end.timeIntervalSince(now)
        let end = block.phase(at: now) == .due && left >= 900 ? block.end : now.addingTimeInterval(block.end.timeIntervalSince(block.start))
        blocks[i].start = now; blocks[i].end = min(end, Day(now, calendar).end(calendar)); blocks[i].work = Work(start: now)
        stretch(id, to: blocks[i].end, now: now, calendar)
    }
    /// The running block asks for this end. A meeting stops it, unless that would leave it with nothing.
    private mutating func stretch(_ id: String, to end: Date, now: Date, _ calendar: Calendar) {
        resize(id, to: end, now: now, calendar)
        if let i = index(id), blocks[i].end.timeIntervalSince(now) < 300 { blocks[i].end = end }
    }
    public mutating func pause(now: Date, _ calendar: Calendar) {
        settle(now: now, calendar)
        guard let block = running(at: now), block.openPause == nil, let i = index(block.id) else { return }
        blocks[i].work!.pauses.append(Pause(start: now))
    }
    /// Goes on with the time that was left: the pause pushes the end back.
    public mutating func resume(now: Date, _ calendar: Calendar) {
        settle(now: now, calendar)
        guard let block = running(at: now), block.openPause != nil, let i = index(block.id) else { return }
        let end = block.projectedEnd(at: now)
        // Gone on with from here: it ends by this clock.
        blocks[i].work!.pauses[blocks[i].work!.pauses.count - 1].end = now; blocks[i].work!.onMac = nil
        blocks[i].end = end
        stretch(block.id, to: end, now: now, calendar)
    }
    /// Only an explicit check completes a task. Pending tasks return to today, even when there is just one.
    @discardableResult
    public mutating func finish(now: Date, _ calendar: Calendar) -> Block? {
        settle(now: now, calendar)
        guard let block = running(at: now), let i = index(block.id) else { return nil }
        close(i, at: block.openPause?.start ?? now)
        date(block.tasks, Day(now, calendar))
        return blocks[i]
    }
    /// «Lo hice»: a past block nobody measured counts as planned.
    public mutating func didIt(_ id: String) {
        guard let i = index(id), !blocks[i].isEvent, blocks[i].work == nil else { return }
        blocks[i].work = Work(start: blocks[i].start, end: blocks[i].end)
    }

    // MARK: Tasks and reminders

    public mutating func complete(_ id: String, _ done: Bool) { if let i = tasks.firstIndex(where: { $0.id == id }) { tasks[i].done = done } }
    /// «Asignarme»: from here on it is one of his. The Mac asks its board first, and says so if somebody else was faster.
    public mutating func take(_ id: String) {
        guard let i = free?.firstIndex(where: { $0.id == id }), task(id) == nil else { return }
        tasks.append(free!.remove(at: i).task)
    }
    /// It keeps the hour it had, that is not seen here; with no day there is none.
    /// A day takes it out of «Esperando» and «Algún día», and one ahead, out of everywhere else; `today`: to tell which it is.
    public mutating func setDue(_ id: String, _ due: Day?, today: Day? = nil) {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].due != due else { return }
        tasks[i].due = due
        guard let due else { tasks[i].time = nil; if tasks[i].bucket == .dated { tasks[i].bucket = nil }; return }
        if let bucket = tasks[i].bucket, !([.next, .doing].contains(bucket) && (today.map { due <= $0 } ?? true)) { tasks[i].bucket = nil }
    }
    /// «En curso», «Siguiente», «Esperando» or «Algún día»: «Con fecha» is a date (`setDue`).
    public mutating func place(_ id: String, _ bucket: TaskBucket) { if let i = tasks.firstIndex(where: { $0.id == id }) { tasks[i].bucket = bucket } }
    public mutating func setPriority(_ id: String, _ priority: Int?) { if let i = tasks.firstIndex(where: { $0.id == id }) { tasks[i].priority = priority } }
    /// A block that is only this task, and says its name, follows it.
    public mutating func rename(_ id: String, _ title: String) {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !title.isEmpty, let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].title != title else { return }
        for b in blocks.indices where blocks[b].tasks == [id] && blocks[b].title == tasks[i].title && blocks[b].work == nil { blocks[b].title = title }
        tasks[i].title = title
    }
    public mutating func removeTask(_ id: String) { note(removed: id); tasks.removeAll { $0.id == id } }
    public mutating func removeReminder(_ id: String) { note(removed: id); reminders.removeAll { $0.id == id } }
    /// What a block is called when nobody names it: the shared project or the default work block title.
    public func name(for tasks: [TaskEntry]) -> String {
        BlockName.automatic(tasks.map { ($0.title, $0.project) })
    }
    public func plan(for block: Block) -> BlockPlan {
        let own = block.tasks.compactMap(task)
        return BlockPlan(id: block.id, title: block.title == name(for: own) ? "" : block.title, start: block.start, length: block.end.timeIntervalSince(block.start), tasks: own.map(\.id))
    }
    public func tasks(of plan: BlockPlan) -> [TaskEntry] { plan.tasks.compactMap { id in task(id) ?? plan.fresh.first { $0.id == id } } }
    /// Makes the block, or leaves it as the editor says, pushing the next ones. nil: it fits nowhere, and nothing changes.
    /// `starting`: it is about to begin, now; the day and the hour chosen meanwhile would push others and move its tasks for nothing.
    public mutating func save(_ plan: BlockPlan, starting: Bool = false, now: Date, _ calendar: Calendar) -> (id: String, others: Int)? {
        var copy = self, plan = plan
        if starting, let own = plan.id.flatMap(block) { plan.start = own.start }
        let own = tasks(of: plan), typed = plan.title.trimmingCharacters(in: .whitespacesAndNewlines), title = typed.isEmpty ? name(for: own) : typed
        copy.tasks.insert(contentsOf: plan.fresh.filter { plan.tasks.contains($0.id) }, at: 0)
        let project = own.first { !$0.project.isEmpty }?.project ?? "", end = plan.start.addingTimeInterval(plan.length)
        var others: Int? = 0
        let id: String
        if let old = plan.id {
            guard let i = copy.index(old), !copy.blocks[i].isEvent else { return nil }
            id = old; copy.blocks[i].tasks = own.map(\.id)
            if copy.blocks[i].work == nil {
                copy.blocks[i].title = title; if !own.isEmpty { copy.blocks[i].project = project }
                let block = copy.blocks[i]
                if plan.start != block.start { copy.blocks[i].end = block.start.addingTimeInterval(plan.length); others = copy.move(id, to: plan.start, now: now, calendar) }
                else if end != block.end { others = copy.resize(id, to: end, now: now, calendar) }
            }
        } else {
            let block = Block(title: title, project: project, start: plan.start, end: end, tasks: own.map(\.id))
            id = block.id; copy.blocks.append(block); others = copy.move(id, to: plan.start, now: now, calendar)
        }
        guard let others, copy.block(id) != nil else { return nil }
        self = copy; return (id, others)
    }
}

extension Agenda {
    public var ids: Set<String> { Set(tasks.map(\.id) + blocks.map(\.id) + reminders.map(\.id) + (free ?? []).map(\.id)) }
}

/// A work block while it is being made or edited: one task, several, or none.
public struct BlockPlan: Codable, Equatable, Sendable {
    /// nil: it does not exist yet.
    public var id: String?
    /// Empty: `Agenda.name(for:)` says it.
    public var title: String
    public var start: Date, length: TimeInterval
    public var tasks: [String]
    /// Written here, not in the list yet.
    public var fresh: [TaskEntry] = []
    public init(id: String? = nil, title: String = "", start: Date, length: TimeInterval = 3600, tasks: [String] = []) {
        self.id = id; self.title = title; self.start = start; self.length = length; self.tasks = tasks
    }
    public var end: Date { start.addingTimeInterval(length) }
    /// Only what he has touched since `opened`, over the block as it is `now`: the Mac may have changed it with the sheet open, or days ago.
    public func over(_ now: BlockPlan, from opened: BlockPlan) -> BlockPlan {
        var plan = now
        if title != opened.title { plan.title = title }
        if start != opened.start { plan.start = start }
        if length != opened.length { plan.length = length }
        plan.tasks.removeAll { opened.tasks.contains($0) && !tasks.contains($0) }
        plan.tasks += tasks.filter { !opened.tasks.contains($0) && !plan.tasks.contains($0) }
        plan.fresh = fresh
        return plan
    }
}

/// One «Deshacer» gives back exactly what the change touched, and nothing written meanwhile (from Siri, the widget or the Mac).
public struct AgendaUndo: Equatable, Sendable {
    let before: Agenda, after: Agenda
    public init(before: Agenda, after: Agenda) { self.before = before; self.after = after }
    /// What it says when a block it had moved has changed since and stays: «Danza ha cambiado y se queda donde está». nil: all of it is back.
    @discardableResult public func apply(to agenda: inout Agenda, now: Date = Date()) -> String? {
        let had = agenda.ids, moved = before.blocks.filter { old in after.block(old.id).map { $0.start != old.start } ?? false }
        let kept = moved.compactMap { old in agenda.block(old.id).flatMap { $0.start == old.start || $0 == after.block(old.id) ? nil : $0 } }
        // The day of a task went with its block: it does not come back alone.
        let tied = Set(kept.flatMap(\.tasks) + moved.filter { old in kept.contains { $0.id == old.id } }.flatMap(\.tasks)).filter { before.task($0)?.due != after.task($0)?.due }
        defer { let has = agenda.ids; agenda.removed?.removeAll(where: has.contains); for id in had.subtracting(has).sorted() { agenda.note(removed: id) } }
        // One written here that comes back, seen again from the Mac: it is the same, also where it could not and its name says how often.
        for new in after.tasks where before.task(new.id) == nil { if let rule = new.rule.flatMap({ TaskRule($0) }), let i = agenda.tasks.firstIndex(where: { $0.id == new.id }), agenda.tasks[i].due == new.due, !agenda.tasks[i].done,
            [new.title, new.title + " (\(rule.spanish))"].contains(agenda.tasks[i].title) { agenda.tasks[i] = new } }
        // What the Mac says since of where it stands and of its minutes is no change of his.
        for new in after.tasks {
            guard let i = agenda.tasks.firstIndex(where: { $0.id == new.id }), agenda.tasks[i] != new else { continue }
            var same = agenda.tasks[i]; same.worked = new.worked; if new.bucket == nil { same.bucket = nil }
            if same == new { agenda.tasks[i] = new }
        }
        Self.revert(&agenda.tasks, before.tasks, after.tasks) { !tied.contains($0.id) }
        // One he had taken is nobody's again, whatever the Mac has said of it since: never deleted, it is somebody's work.
        if let old = before.free, let new = after.free {
            for one in old where !new.contains(where: { $0.id == one.id }) && before.task(one.id) == nil {
                agenda.tasks.removeAll { $0.id == one.id }
                if agenda.free?.contains(where: { $0.id == one.id }) != true { agenda.free = (agenda.free ?? []) + [one] }
            }
        }
        // What is running now started after this change: it stays, and what had ended stays ended. The task a block turned into, changed since, is the
        // one that counts: the block does not come back beside it.
        let running = agenda.blocks.first { $0.work != nil && $0.work!.end == nil }?.id, turned = Set(agenda.tasks.map(\.id))
        Self.revert(&agenda.blocks, before.blocks, after.blocks) { old in
            !(old.work != nil && old.work!.end == nil && running != nil && running != old.id) && !turned.contains("t-" + old.id)
        }
        // Ended by mistake and going on: what went by in between is a pause, as on the Mac.
        for i in agenda.blocks.indices {
            guard let old = before.blocks.first(where: { $0.id == agenda.blocks[i].id }), old == agenda.blocks[i], old.work != nil, old.work!.end == nil, old.openPause == nil,
                  let ended = after.block(old.id)?.work?.end, now.timeIntervalSince(ended) >= 1 else { continue }
            agenda.blocks[i].work!.pauses.append(Pause(start: ended, end: now)); agenda.blocks[i].work!.onMac = nil; agenda.blocks[i].end = old.end.addingTimeInterval(now.timeIntervalSince(ended))
        }
        Self.revert(&agenda.reminders, before.reminders, after.reminders)
        if var far = agenda.further { Self.revert(&far, before.further ?? [], after.further ?? []); agenda.further = far }
        // What he had answered to a date still to come: unanswered, it asks again.
        for key in Set((before.answers ?? [:]).keys).union((after.answers ?? [:]).keys) where before.answers?[key] != after.answers?[key] && agenda.answers?[key] == after.answers?[key] {
            agenda.answers?[key] = before.answers?[key]
        }
        // The steps already done of a block that comes back left the file with it.
        for block in before.blocks where !after.blocks.contains(where: { $0.id == block.id }) && agenda.block(block.id) != nil {
            agenda.tasks += block.tasks.filter { agenda.task($0) == nil }.compactMap { id in before.tasks.first { $0.id == id && $0.done } }
        }
        // A task that comes back goes to its blocks too: the Mac took it out of them when it was deleted.
        for old in before.tasks where !after.tasks.contains(where: { $0.id == old.id }) && agenda.task(old.id) != nil {
            for block in before.blocks { if let place = block.tasks.firstIndex(of: old.id), let i = agenda.blocks.firstIndex(where: { $0.id == block.id }), !agenda.blocks[i].tasks.contains(old.id) {
                agenda.blocks[i].tasks.insert(old.id, at: min(place, agenda.blocks[i].tasks.count))
            } }
        }
        return kept.first.map { "\($0.title) ha cambiado y se queda donde está" + (kept.count > 1 ? ", y \(kept.count - 1) más" : "") }
    }
    private static func revert<T: Identifiable & Equatable>(_ now: inout [T], _ before: [T], _ after: [T], where fits: (T) -> Bool = { _ in true }) {
        for new in after where !before.contains(where: { $0.id == new.id }) { now.removeAll { $0.id == new.id && $0 == new } }
        for (i, old) in before.enumerated() where fits(old) {
            guard let changed = after.first(where: { $0.id == old.id }) else {
                if !now.contains(where: { $0.id == old.id }) { now.insert(old, at: min(i, now.count)) }
                continue
            }
            if changed != old, let j = now.firstIndex(of: changed) { now[j] = old }
        }
    }
}
