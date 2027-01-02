import CaptureDomain
import Foundation
import TasksDomain

/// A plan is a reminder of his that takes days in the calendar («Bilbao», the 7th; «Ana», from the 4th to the 6th), with what has to be done for it inside.
/// The app does not ask how it goes: it only remembers it for him, and brings it back in time.
extension Reminder {
    public var isPlan: Bool { tasks != nil && !yearly }
    /// Its last day.
    public var last: Day { until.map { max($0, day) } ?? day }
    public func takes(_ day: Day) -> Bool { self.day <= day && day <= last }
}
extension Agenda {
    /// Those that have not ended, also the far ones, the nearest first.
    public func plans(from today: Day) -> [Reminder] {
        var seen = Set<String>()
        return (reminders + (further ?? [])).filter { $0.isPlan && $0.last >= today && seen.insert($0.id).inserted }.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
    }
    public func plan(_ id: String) -> Reminder? { (reminders + (further ?? [])).first { $0.id == id && $0.isPlan } }
    public func plan(of task: String) -> Reminder? { (reminders + (further ?? [])).first { $0.isPlan && $0.tasks!.contains(task) } }
    /// What is left to do for it, in the order of the list.
    public func pending(_ plan: Reminder, at now: Date) -> [TaskEntry] { let own = Set(plan.tasks ?? []); return pending(at: now).filter { own.contains($0.id) } }

    /// «Más tarde», by what each is for; then what has a day, and what does not.
    public func later(at now: Date, _ calendar: Calendar) -> [LaterGroup] {
        let board = board(at: now, calendar); var left = TaskBucket.later.flatMap { board[$0] ?? [] }, groups: [LaterGroup] = []
        for plan in plans(from: Day(now, calendar)) {
            let own = Set(plan.tasks ?? []), ids = Set(left.map(\.id)).intersection(own)
            guard !ids.isEmpty else { continue }
            groups.append(LaterGroup(plan: plan, bucket: .dated, tasks: pending(at: now).filter { ids.contains($0.id) })); left.removeAll { ids.contains($0.id) }
        }
        let rest = Set(left.map(\.id)), dated = (board[.dated] ?? []).filter { rest.contains($0.id) }, loose = pending(at: now).filter { task in rest.contains(task.id) && !dated.contains { $0.id == task.id } }
        if !dated.isEmpty { groups.append(LaterGroup(plan: nil, bucket: .dated, tasks: dated)) }
        if !loose.isEmpty { groups.append(LaterGroup(plan: nil, bucket: .someday, tasks: loose)) }
        return groups
    }

    // MARK: Changing them

    private mutating func edit(_ id: String, _ change: (inout Reminder) -> Void) {
        if let i = reminders.firstIndex(where: { $0.id == id }) { change(&reminders[i]) }
        if let i = further?.firstIndex(where: { $0.id == id }) { change(&further![i]) }
    }
    /// Its id says it is of the calendar, as the Mac's.
    @discardableResult public mutating func addPlan(_ title: String, _ day: Day, until: Day? = nil, tasks: [String] = []) -> String {
        let id = "event:" + UUID().uuidString
        reminders.append(Reminder(id: id, title: title, day: day, until: until.flatMap { $0 > day ? $0 : nil }, tasks: []))
        for task in tasks { put(task, in: id) }
        return id
    }
    /// Inside that plan and in no other; nil: in none. Put aside by hand before, now it is for that.
    public mutating func put(_ task: String, in plan: String?) {
        for other in (reminders + (further ?? [])) where other.id != plan && other.tasks?.contains(task) == true { edit(other.id) { $0.tasks!.removeAll { $0 == task } } }
        guard let plan, self.plan(plan)?.tasks?.contains(task) == false else { return }
        edit(plan) { $0.tasks!.append(task) }
        if let i = tasks.firstIndex(where: { $0.id == task }), tasks[i].bucket != .doing { tasks[i].bucket = nil }
    }
    public mutating func change(plan id: String, title: String, day: Day, until: Day?) {
        edit(id) { $0.title = title; $0.day = day; $0.until = until.flatMap { $0 > day ? $0 : nil } }
    }
    /// What was inside stays in the list.
    public mutating func removePlan(_ id: String) { note(removed: id); reminders.removeAll { $0.id == id }; further?.removeAll { $0.id == id } }
}
public struct LaterGroup: Identifiable, Equatable, Sendable {
    public var plan: Reminder?
    public var bucket: TaskBucket
    public var tasks: [TaskEntry]
    public init(plan: Reminder?, bucket: TaskBucket, tasks: [TaskEntry]) { self.plan = plan; self.bucket = bucket; self.tasks = tasks }
    public var id: String { plan?.id ?? bucket.rawValue }
}

// MARK: Said whole

extension Agenda {
    public var sensePlans: [CaptureSense.Plan] { plans(from: Day(year: 1, month: 1, day: 1)).map { .init(name: $0.title, day: $0.day.description, until: $0.until?.description) } }
    /// What a sentence became: everything new, the plan it is for and how it is told.
    public struct Sensed: Equatable, Sendable { public var parts: [String], plan: String?, title: String, said: String }

    /// Each thing where it goes, in place of `raw`, that is how he said it. nil: that one is no longer as it was left, and what he did with it stays.
    public mutating func apply(_ sense: CaptureSense, insteadOf raw: String, _ line: String, now: Date, _ calendar: Calendar) -> Sensed? {
        guard let old = jotted(raw, now: now, calendar), task(raw)?.done != true, old.title == line || block(raw) != nil || task(raw) != nil && CaptureSense.same(old.title, line) else { return nil }
        drop(raw)
        var parts: [String] = [], plan: String?
        for one in sense.plans {
            guard let day = Day(one.day) else { continue }
            let until = one.until.flatMap { Day($0) }
            if let there = plans(from: Day(now, calendar)).first(where: { CaptureSense.same($0.title, one.name) }) { change(plan: there.id, title: there.title, day: day, until: until); plan = plan ?? there.id }
            else { let id = addPlan(one.name, day, until: until); parts.append(id); plan = plan ?? id }
        }
        func named(_ name: String?) -> String? { name.flatMap { name in plans(from: Day(now, calendar)).first { CaptureSense.same($0.title, name) }?.id } }
        for event in sense.events {
            guard let day = Day(event.day), case let clock = event.time.split(separator: ":").compactMap({ Int($0) }), clock.count == 2 else { continue }
            // It is at its hour, whatever there is: a dinner makes no room for itself, nor gives way.
            let start = day.at(minutes: clock[0] * 60 + clock[1], calendar), block = Block(title: event.title, start: start, end: start.addingTimeInterval(TimeInterval(event.minutes * 60)))
            blocks.append(block); parts.append(block.id); plan = plan ?? named(event.plan)
        }
        // In the list as he said them.
        let done = parts.count
        for task in sense.tasks.reversed() {
            let entry = TaskEntry(title: task.title, due: task.day.flatMap { Day($0) })
            tasks.insert(entry, at: 0); parts.insert(entry.id, at: done)
            plan = plan ?? named(task.plan)
        }
        for (entry, task) in zip(parts.dropFirst(done), sense.tasks) { if let id = named(task.plan) { put(entry, in: id) } }
        let count = sense.events.count + sense.tasks.count, name = plan.flatMap { self.plan($0)?.title }
        return Sensed(parts: parts, plan: plan, title: name ?? line, said: (name.map { $0 + (count > 0 ? ", " : ", en el calendario") } ?? "") + (count == 0 ? "" : count == 1 ? "1 cosa" : "\(count) cosas"))
    }
}

// MARK: Bringing it back

/// What a notice of something pending can do: «Hecho», if it speaks of one thing, and «Luego», that asks for no day: it comes back by itself.
public struct Nudge: Codable, Equatable, Sendable {
    public var key: String, task: String?
}
public enum NudgeAnswer: String, Sendable { case done = "hecho", later = "sigue" }

public enum NudgePlan {
    static let prefix = "sigue-"
    /// How many days before a plan what it lacks is said: with time, and closer each time.
    static let before = [21, 7, 4, 2, 1]
    /// The evening before, when it was written down with no morning left.
    static let evening = 20 * 60

    struct Place: Equatable { var key: String, morning: Day, title: String, body: String, line: String, task: String? }

    static func places(_ agenda: Agenda, now: Date, _ calendar: Calendar) -> (mornings: [Place], tonight: [Place]) {
        let today = Day(now, calendar), first = NoticePlan.nine(today, calendar) > now ? today : today.adding(1, calendar)
        var mornings: [Place] = [], tonight: [Place] = []
        for plan in agenda.plans(from: today) where plan.day > today {
            let open = agenda.pending(plan, at: now); guard !open.isEmpty else { continue }
            func place(_ day: Day) -> Place {
                let when = Spanish.date(plan.day, from: day, calendar), one = open.count == 1 ? open[0] : nil
                return Place(key: plan.id, morning: day, title: one?.title ?? "\(plan.title) es \(when)", body: one == nil ? open.prefix(6).map(\.title).joined(separator: "\n") : "\(plan.title) es \(when).",
                             line: "\(plan.title), \(when): " + open[0].title.prefix(1).lowercased() + open[0].title.dropFirst() + (open.count > 1 ? " y \(open.count - 1) más" : ""), task: one?.id)
            }
            var days = Set(before.map { plan.day.adding(-$0, calendar) })
            // «Luego»: the morning after.
            if case let .later(day)? = agenda.answers?[prefix + plan.id] { days.insert(day.adding(1, calendar)) }
            let coming = days.filter { $0 >= first && $0 < plan.day }
            mornings += coming.sorted().map(place)
            if coming.isEmpty, plan.day == today.adding(1, calendar), today.at(minutes: evening, calendar) > now { tonight.append(place(today)) }
        }
        return (mornings, tonight)
    }
    /// What has no day and is for nothing in particular comes back on Sundays, one each time, so that it is not lost at the bottom of the list. What his
    /// boards of work have he sees there.
    static func loose(_ agenda: Agenda, now: Date, _ calendar: Calendar) -> [Place] {
        let today = Day(now, calendar), first = NoticePlan.nine(today, calendar) > now ? today : today.adding(1, calendar), start = Day(year: 2026, month: 1, day: 4)
        let list = agenda.pending(at: now).filter { task in task.due == nil && task.origin != "notion" && task.repeats != true && agenda.plan(of: task.id) == nil && agenda.bucket(task, at: now, calendar) != .doing }.sorted { $0.id < $1.id }
        guard !list.isEmpty else { return [] }
        let sunday = first.adding((7 - first.weekday(calendar)) % 7, calendar)
        return [sunday, sunday.adding(7, calendar)].map { day in
            let task = list[((day.days(since: start, calendar) / 7) % list.count + list.count) % list.count]
            return Place(key: task.id, morning: day, title: task.title, body: "Sigue pendiente, sin fecha.", line: task.title, task: task.id)
        }
    }
    static func notice(_ place: Place, at: Date) -> PlannedNotice {
        var notice = PlannedNotice(id: "\(prefix)\(place.key)-\(place.morning)", title: place.title, body: place.body, at: at)
        notice.nudge = Nudge(key: prefix + place.key, task: place.task); return notice
    }
}
extension Agenda {
    /// Perhaps pressed late: what was done since stays done.
    public mutating func answer(_ nudge: Nudge, _ answer: NudgeAnswer, now: Date, _ calendar: Calendar) {
        switch answer {
        case .done: if let task = nudge.task { complete(task, true) }
        case .later: answers = (answers ?? [:]).merging([nudge.key: .later(Day(now, calendar))]) { $1 }
        }
    }
    /// A plan the day it comes: what there is at its hours, and what was left.
    func says(_ plan: Reminder, on day: Day, now: Date, _ calendar: Calendar) -> String {
        let hours = blocks(on: day, calendar).filter { $0.join == nil }.prefix(4).map { Spanish.clock($0.start, calendar) + " · " + $0.title }, left = pending(plan, at: now).prefix(4).map(\.title)
        return (hours + (left.isEmpty ? [] : ["Falta: " + left.joined(separator: ", ")])).joined(separator: "\n")
    }
}
