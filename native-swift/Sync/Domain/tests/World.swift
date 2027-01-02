import Foundation
@testable import SyncDomain

/// SplitMix64: the same seed is the same story.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed); state = next() ^ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func roll(_ n: Int) -> Int { Int.random(in: 0..<n, using: &self) }
    mutating func chance(_ percent: Int) -> Bool { roll(100) < percent }
}

let base = Date(timeIntervalSince1970: 1_798_588_800)
func at(_ hour: Double) -> Date { base.addingTimeInterval(hour * 3600) }
func span(_ a: Double, _ b: Double) -> SyncSpan { SyncSpan(start: at(a), end: at(b)) }

/// A disk that can fail before writing, or write and take the app with it.
final class Disk: SyncStore {
    enum Next { case fine, fails, writesAndDies }
    var data: Data?, next: () -> Next = { .fine }, died: () -> Void = {}, dead = false, saves = 0
    func load() throws -> Data? { data }
    func save(_ new: Data) throws {
        if dead { throw CocoaError(.fileWriteUnknown) }
        switch next() {
        case .fine: data = new; saves += 1
        case .fails: throw CocoaError(.fileWriteOutOfSpace)
        case .writesAndDies: data = new; dead = true; died(); throw CocoaError(.fileWriteUnknown)
        }
    }
}

/// The organizer in memory: it survives the death of the sync, as Google and the local task store do.
@MainActor final class World: SyncHost {
    var tasks: [String: SyncTask] = [:], blocks: [String: SyncBlock] = [:], open: SyncWork?, reminders: [String: SyncReminder] = [:]
    var done: [String: SyncDone] = [:]
    /// Nobody's, and those somebody else took without the phone knowing.
    var free: [String: SyncTask] = [:]
    func free(_ id: String) -> Bool { free[id] != nil }
    var stretches: [String: [String: DateInterval]] = [:] // block → step → hours
    var unready: String?
    /// The app dies right after making a change, before writing it down.
    var diesAfter: () -> Bool = { false }, died: () -> Void = {}, dead = false
    /// Google or Todoist says no.
    var refuses: (SyncOp) -> SyncResult? = { _ in nil }
    var created: [String: Int] = [:], performed: [String: Int] = [:], deleted = Set<String>()
    var clock = at(9)
    /// Where the Mac is: «today» and the days of the photo depend on it.
    var calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }()
    /// Every text each thing has had, and what was removed on purpose: whatever is in neither is lost.
    var texts: [String: Set<String>] = [:], removed = Set<String>()
    /// A value written over one its author had not seen.
    var trampled: [String] = []
    /// A block under way whose beginning an order moved.
    var dragged: [String] = []
    var today: Date { calendar.startOfDay(for: clock) }

    /// Where the Mac itself took each block from.
    var asides: [String: SyncSpan] = [:]
    func aside(_ id: String, from span: SyncSpan) -> Bool { asides[id] == span }
    func task(_ id: String) -> SyncTask? { tasks[id] }
    func block(_ id: String, near: Date?) -> SyncBlock? { blocks[id] }
    /// What `finish` answers: Google refusing something it had already shown.
    var ends: (String) -> SyncResult = { _ in .done }
    func finish(_ order: String) async -> SyncResult { ends(order) }
    /// What does not get there stays here on its way, as in the Mac's queue.
    var keeps = false, going = Set<String>()
    func waits(_ step: String) -> Bool { going.contains(step) }
    func withdraw(_ step: String) async -> SyncResult? { going.remove(step) == nil ? nil : .done }
    func work() -> SyncWork? { open }
    func sameDay(_ one: Date, _ other: Date) -> Bool { calendar.isDate(one, inSameDayAs: other) }
    func picture() -> SyncPicture {
        let days = SyncSpan(start: today, end: calendar.date(byAdding: .day, value: 3, to: today)!)
        var picture = SyncPicture(days: days, tasks: tasks.values.filter { !$0.done }.sorted { $0.id < $1.id },
            blocks: blocks.values.filter { $0.span.end > days.start && $0.span.start < days.end }.map { block in
                var block = block
                for index in block.tasks.indices { if let task = tasks[block.tasks[index].id] { block.tasks[index].done = task.done; block.tasks[index].title = task.title } }
                return block
            }.sorted { ($0.span.start, $0.id) < ($1.span.start, $1.id) },
            work: open, reminders: reminders.values.sorted { $0.id < $1.id }, doneToday: done.values.filter { $0.at >= today }.sorted { ($0.at, $0.id) < ($1.at, $1.id) })
        if !free.isEmpty { picture.free = free.values.sorted { $0.id < $1.id } }
        return picture
    }
    func perform(_ step: SyncStep) async -> SyncResult {
        guard !dead else { return .later("muerta") }
        await Task.yield()
        if let no = refuses(step.op) { if keeps { going.insert(step.id) }; return no }
        going.remove(step.id)
        performed[step.id, default: 0] += 1
        watch(step.op)
        make(step)
        if diesAfter() { dead = true; died(); return .later("muerta") }
        return .done
    }
    /// The rule for «both changed it»: only over the value its author saw.
    private func watch(_ op: SyncOp) {
        func see<T: Equatable>(_ now: T?, _ from: T, _ to: T, _ what: String) { if let now, now != from, now != to { trampled.append("\(what): \(now) → \(to), seen \(from)") } }
        switch op {
        case let .setTitle(id, from, to): see(tasks[id]?.title, from, to, id)
        case let .setPriority(id, _, from, to): see(tasks[id]?.priority, from, to, id)
        case let .setDue(id, from, to): if let task = tasks[id] { see(.some(task.due), from, to, id) }
        case let .changeBlock(id, from, to):
            see(blocks[id]?.span, from, to, id)
            if open?.block == id, let old = blocks[id]?.span, old.start != to.start { dragged.append("\(id): \(old) → \(to)") }
        case let .editBlock(id, _, from, to) where from.title != to.title: see(blocks[id]?.title, from.title, to.title, id)
        default: break
        }
    }
    func make(_ step: SyncStep) {
        defer {
            for (id, task) in tasks { texts[id, default: []].insert(task.title) }
            for (id, block) in blocks { texts[id, default: []].insert(block.title) }
        }
        switch step.op {
        case let .createTask(id, title, due, detail): if tasks[id] == nil { tasks[id] = SyncTask(id: id, title: title, project: detail?.project ?? "", due: due, priority: detail?.priority ?? 4); created[id, default: 0] += 1 }
        case let .completeTask(id, value):
            tasks[id]?.done = value
            if value, let task = tasks[id] { done[id] = SyncDone(id: id, title: task.title, project: task.project, at: clock, due: task.due, priority: task.priority) } else { done[id] = nil }
        case let .setDue(id, _, to): tasks[id]?.due = to
        case let .placeTask(id, _, _, to): tasks[id]?.bucket = to
        case .setPlan: break // The calendar's, that this world does not have: `organizerPlanChecks`.
        case let .setTitle(id, _, to): tasks[id]?.title = to
        case let .setPriority(id, _, _, to): tasks[id]?.priority = to
        case let .claimTask(id, _, _, taken): if taken { if let one = free.removeValue(forKey: id) { tasks[id] = one } } else if let one = tasks.removeValue(forKey: id) { free[id] = one }
        case let .editBlock(id, _, from, to): if let old = blocks[id] { blocks[id]?.title = from.title == to.title ? old.title : to.title; blocks[id]?.tasks = to.merged(into: old.tasks, from: from) }
        case let .deleteTask(id, _, _): tasks[id] = nil; done[id] = nil; deleted.insert(id); created[id] = nil; for key in blocks.keys { blocks[key]?.tasks.removeAll { $0.id == id } }
        case let .createBlock(id, title, span, list): if blocks[id] == nil { blocks[id] = SyncBlock(id: id, title: title, span: span, tasks: list); created[id, default: 0] += 1 }
        case let .changeBlock(id, _, to):
            if open?.block == id, let target = open?.target, let old = blocks[id]?.span { open?.target = max(60, target + Int(to.end.timeIntervalSince(old.end))) }
            blocks[id]?.span = to
        case let .removeBlock(id, _, _, _): blocks[id] = nil; removed.insert(id); if open?.block == id { open = nil }; created[id] = nil
        case let .startWork(id, at):
            guard !step.ended else { return }
            // Going on after a pause: what was left.
            if open?.block == id { if open?.since == nil { open?.since = at }; return }
            // What is left of its hours, or of what was planned if it goes on, as the Mac counts it down.
            let done = blocks[id]?.worked ?? 0, left = blocks[id].map { max(60, done > 0 ? Int($0.span.duration) - done : Int($0.span.end.timeIntervalSince(max(at, $0.span.start)))) } ?? 3600
            open = SyncWork(block: id, title: blocks[id]?.title ?? "", since: at, done: done, target: done + left); blocks[id]?.finished = false
        case let .pauseWork(id, _, since, at): note(id, step.id, since, at); if open?.block == id { open?.since = nil; open?.done = blocks[id]?.worked ?? 0 }
        case let .finishWork(id, _, since, at): note(id, step.id, since, at); if open?.block == id { open = nil }; blocks[id]?.finished = true; blocks[id]?.workedUntil = at
        case let .logWork(id, _, span): note(id, step.id, span.start, span.end); blocks[id]?.finished = true
        // Undone as an order or asked by itself (the iPhone's «Deshacer»): those hours go.
        case let .unlogWork(id, _, span):
            for (key, hours) in stretches[id] ?? [:] where key == step.undoes || hours == DateInterval(start: span.start, end: span.end) { stretches[id]?[key] = nil }
            blocks[id]?.finished = false; total(id)
        case let .addReminder(reminder): reminders[reminder.id] = reminder
        case .note, .correctTime, .describePause: break
        case let .removeReminder(reminder): reminders[reminder.id] = nil; removed.insert(reminder.id)
        }
    }
    private func note(_ id: String, _ step: String, _ since: Date?, _ at: Date) {
        if let since, at > since { stretches[id, default: [:]][step] = DateInterval(start: since, end: at) }
        total(id)
    }
    /// Two that end the same session say the same hours: they count once, as in the Mac's history.
    private func total(_ id: String) {
        var sum = 0.0, until = Date.distantPast
        for part in (stretches[id] ?? [:]).values.sorted(by: { $0.start < $1.start }) where part.end > until { sum += part.end.timeIntervalSince(max(part.start, until)); until = part.end }
        blocks[id]?.worked = Int(sum)
    }
}

/// The transport of a process that can die: from then on it does nothing.
@MainActor final class Line: SyncTransport {
    let inner: SyncTransport; var dead = false
    init(_ inner: SyncTransport) { self.inner = inner }
    private func alive() throws { if dead { throw SyncTransportError.offline(after: nil) } }
    func send(_ parcels: [SyncParcel]) async throws { try alive(); try await inner.send(parcels) }
    func remove(_ ids: [String]) async throws { try alive(); try await inner.remove(ids) }
    func photo() async throws -> Data? { try alive(); return try await inner.photo() }
    func publish(_ photo: Data) async throws { try alive(); try await inner.publish(photo) }
    func orders(since token: Data?) async throws -> SyncOrderBatch { try alive(); return try await inner.orders(since: token) }
}

func need(_ ok: Bool, _ what: @autoclosure () -> String) throws { if !ok { throw NSError(domain: what(), code: 1) } }
