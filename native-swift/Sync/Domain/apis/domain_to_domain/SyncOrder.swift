import Foundation

/// One change asked by a client (the iPhone, Claude). Values are absolute and carry what the client saw (`from`), so applying one twice
/// changes nothing and a change made meanwhile on the Mac is noticed instead of overwritten.
public enum SyncOp: Codable, Hashable, Sendable {
    /// `id` is made on the phone (`UUID().uuidString`) and stays the task's id.
    case createTask(id: String, title: String, due: SyncDue?, detail: SyncTaskDetail? = nil)
    /// `done: false` reopens it.
    case completeTask(id: String, done: Bool)
    case setDue(task: String, from: SyncDue?, to: SyncDue?)
    case setTitle(task: String, from: String, to: String)
    /// 1 (most urgent) … 4 (none).
    case setPriority(task: String, title: String, from: Int, to: Int)
    /// Where it stands (`SyncTask.bucket`). «dated» is as its date says; another day is `setDue`.
    case placeTask(id: String, title: String, from: String, to: String)
    /// He takes a task of nobody's (`SyncPicture.free`), or gives it back: its undo. `backlog`: where it was, to put it back there.
    case claimTask(id: String, title: String, backlog: Bool, taken: Bool)
    /// The undo of `createTask`.
    case deleteTask(id: String, title: String, due: SyncDue?)
    /// `id` is made on the phone and stays the block's id.
    case createBlock(id: String, title: String, span: SyncSpan, tasks: [SyncBlockTask])
    /// Move or stretch, also the block under way («+15 min» is stretching it).
    case changeBlock(id: String, from: SyncSpan, to: SyncSpan)
    /// Its name and its tasks. Only what differs between `from` and `to` changes: a task put in it on the Mac meanwhile stays.
    case editBlock(id: String, at: Date, from: SyncBlockText, to: SyncBlockText)
    case removeBlock(id: String, title: String, span: SyncSpan, tasks: [SyncBlockTask])
    /// Start, or go on after a pause or after finishing.
    case startWork(block: String, at: Date)
    /// `since`: start of the stretch the phone was showing. The Mac records whatever of `since…at` it did not measure itself.
    case pauseWork(block: String, title: String, since: Date?, at: Date)
    case finishWork(block: String, title: String, since: Date?, at: Date)
    /// «Lo hice»: a past block counted as worked in full.
    case logWork(block: String, title: String, span: SyncSpan)
    case unlogWork(block: String, title: String, span: SyncSpan)
    case correctTime(block: String, from: SyncStretch, start: Date, end: Date?)
    case describePause(block: String, start: Date, from: String?, to: String?, register: Bool)
    case addReminder(SyncReminder)
    case removeReminder(SyncReminder)
    /// A plan of the calendar and what is inside: made (`from` nil), changed, or taken away (`to` nil). Of its tasks, only what differs between both changes.
    case setPlan(from: SyncReminder?, to: SyncReminder?)
    /// What he answered to a notice that came before its date, for a phone that begins again. Only the phone reads it.
    case note(key: String, value: String)

    /// What it acts on: orders that share something keep their order even if one of them has to wait.
    public var touches: [String] {
        switch self {
        case let .createTask(id, _, _, _), let .completeTask(id, _), let .setDue(id, _, _), let .deleteTask(id, _, _), let .setTitle(id, _, _), let .setPriority(id, _, _, _), let .claimTask(id, _, _, _), let .placeTask(id, _, _, _): [id]
        case let .createBlock(id, _, _, tasks), let .removeBlock(id, _, _, tasks): [id] + tasks.map(\.id)
        case let .changeBlock(id, _, _), let .correctTime(id, _, _, _), let .describePause(id, _, _, _, _): [id]
        case let .editBlock(id, _, from, to): [id] + (from.tasks + to.tasks).map(\.id)
        case let .startWork(id, _), let .pauseWork(id, _, _, _), let .finishWork(id, _, _, _), let .logWork(id, _, _), let .unlogWork(id, _, _): [id, "work"]
        case let .addReminder(reminder), let .removeReminder(reminder): [reminder.id]
        case let .setPlan(from, to): Array(Set([from, to].compactMap { $0 }.flatMap { [$0.id] + ($0.tasks ?? []).map(\.id) })).sorted()
        case let .note(key, _): ["aviso:" + key]
        }
    }
    /// The change that takes it back; nil when there is none (starting a session: finish it).
    func inverse(at now: Date) -> SyncOp? {
        switch self {
        case let .createTask(id, title, due, _): .deleteTask(id: id, title: title, due: due)
        case let .completeTask(id, done): .completeTask(id: id, done: !done)
        case let .setDue(task, from, to): .setDue(task: task, from: to, to: from)
        case let .setTitle(task, from, to): .setTitle(task: task, from: to, to: from)
        case let .setPriority(task, title, from, to): .setPriority(task: task, title: title, from: to, to: from)
        case let .claimTask(id, title, backlog, taken): .claimTask(id: id, title: title, backlog: backlog, taken: !taken)
        case let .placeTask(id, title, from, to): .placeTask(id: id, title: title, from: to, to: from)
        case let .editBlock(id, at, from, to): .editBlock(id: id, at: at, from: to, to: from)
        case let .correctTime(id, from, start, end):
            .correctTime(block: id, from: SyncStretch(session: from.session, index: from.index, start: start, end: end), start: from.start, end: from.end)
        case let .describePause(id, start, from, to, register):
            register ? nil : .describePause(block: id, start: start, from: to, to: from, register: false)
        case .deleteTask, .startWork, .note: nil
        case let .createBlock(id, title, span, tasks): .removeBlock(id: id, title: title, span: span, tasks: tasks)
        case let .changeBlock(id, from, to): .changeBlock(id: id, from: to, to: from)
        case let .removeBlock(id, title, span, tasks): .createBlock(id: id, title: title, span: span, tasks: tasks)
        case let .pauseWork(block, _, _, _), let .finishWork(block, _, _, _): .startWork(block: block, at: now)
        case let .logWork(block, title, span): .unlogWork(block: block, title: title, span: span)
        case let .unlogWork(block, title, span): .logWork(block: block, title: title, span: span)
        case let .addReminder(reminder): .removeReminder(reminder)
        case let .removeReminder(reminder): .addReminder(reminder)
        case let .setPlan(from, to): .setPlan(from: to, to: from)
        }
    }
    /// What Ángel would call it.
    var title: String? {
        switch self {
        case let .createTask(_, title, _, _), let .deleteTask(_, title, _), let .createBlock(_, title, _, _), let .removeBlock(_, title, _, _),
             let .pauseWork(_, title, _, _), let .finishWork(_, title, _, _), let .logWork(_, title, _), let .unlogWork(_, title, _),
             let .setTitle(_, _, title), let .setPriority(_, title, _, _), let .claimTask(_, title, _, _), let .placeTask(_, title, _, _): title
        case let .editBlock(_, _, _, to): to.title
        case let .addReminder(reminder), let .removeReminder(reminder): reminder.title
        case let .setPlan(from, to): to?.title ?? from?.title
        default: nil
        }
    }
}

/// What a block says: its name and its tasks.
public struct SyncBlockText: Codable, Hashable, Sendable {
    public var title: String, tasks: [SyncBlockTask]
    public init(title: String, tasks: [SyncBlockTask]) { self.title = title; self.tasks = tasks }
    /// `list` with the tasks that `self` lacks taken out and the ones it adds put at the end.
    public func merged(into list: [SyncBlockTask], from old: SyncBlockText) -> [SyncBlockTask] {
        let had = Set(old.tasks.map(\.id)), has = Set(tasks.map(\.id)), kept = list.filter { has.contains($0.id) || !had.contains($0.id) }
        return kept + tasks.filter { new in !had.contains(new.id) && !kept.contains { $0.id == new.id } }
    }
}

extension SyncReminder {
    /// `old` with what this one changed of `from`, and nothing else.
    public func merged(into old: SyncReminder, from: SyncReminder) -> SyncReminder {
        var new = old
        if title != from.title { new.title = title }
        if due != from.due || until != from.until { new.due = due; new.until = until }
        new.tasks = SyncBlockText(title: title, tasks: tasks ?? []).merged(into: old.tasks ?? [], from: SyncBlockText(title: from.title, tasks: from.tasks ?? []))
        return new
    }
}

/// What a new task may carry besides its text and date.
public struct SyncTaskDetail: Codable, Hashable, Sendable {
    /// The project's name, as `SyncTask.project` shows it. Unknown, the order is refused.
    public var project: String?
    /// 1 (most urgent) … 4 (none).
    public var priority: Int?
    public var minutes: Int?
    /// The page or message it is about, as `TaskLink.clean` leaves it (the Mac cleans it again). Saved in the task's notes.
    public var link: String?
    /// How often it comes back (`TaskRule`), from its date on. A Mac that does not know of it makes it once.
    public var repeats: String?
    public init(project: String? = nil, priority: Int? = nil, minutes: Int? = nil, link: String? = nil, repeats: String? = nil) {
        self.project = project; self.priority = priority; self.minutes = minutes; self.link = link; self.repeats = repeats
    }
}

/// One gesture, or a whole batch («organiza mi tarde»): everything in it is applied, or nothing is, and one «Deshacer» takes it all back.
public struct SyncOrder: Codable, Hashable, Sendable, Identifiable {
    public var needs: Int
    public var id: String
    /// The client's queue it comes from and its place in it (1, 2, 3…): the order of one phone's changes, without clocks.
    public var device: String, number: Int
    /// For people, never to decide anything.
    public var at: Date
    /// The order this one undoes.
    public var undoes: String?
    /// The days it was decided on, as they were. Any of them changed: nothing of it is applied.
    public var reading: [SyncReading]?
    /// What it acts on, readable even by a Mac that does not know its changes yet.
    public var touches: [String]
    public var ops: [SyncOp]
    /// What it is about, for a notice.
    public var title: String
    public init(id: String = UUID().uuidString, device: String, number: Int, at: Date, ops: [SyncOp], reading: [SyncReading] = [], undoes: String? = nil, title: String? = nil, needs: Int = 1) {
        self.needs = needs; self.id = id; self.device = device; self.number = number; self.at = syncSecond(at); self.undoes = undoes; self.ops = SyncOrder.merged(ops)
        self.reading = reading.isEmpty ? nil : reading
        touches = Array(Set(ops.flatMap(\.touches))).sorted(); self.title = title ?? ops.lazy.compactMap(\.title).first ?? ""
    }
    /// The changes that take it back, or nil when one of them has none.
    public func undoing(at now: Date) -> [SyncOp]? {
        let back = ops.reversed().compactMap { $0.inverse(at: now) }
        return back.count == ops.count ? back : nil
    }
    /// Two changes of the same value are one, from the first to the last.
    static func merged(_ ops: [SyncOp]) -> [SyncOp] {
        var result: [SyncOp] = []
        for op in ops {
            switch op {
            case let .setDue(id, _, to):
                if let index = result.firstIndex(where: { if case .setDue(id, _, _) = $0 { true } else { false } }), case let .setDue(_, from, _) = result[index] {
                    result[index] = .setDue(task: id, from: from, to: to)
                } else { result.append(op) }
            case let .changeBlock(id, _, to):
                if let index = result.firstIndex(where: { if case .changeBlock(id, _, _) = $0 { true } else { false } }), case let .changeBlock(_, from, _) = result[index] {
                    result[index] = .changeBlock(id: id, from: from, to: to)
                } else { result.append(op) }
            default: result.append(op)
            }
        }
        return result
    }
}

/// The part of an order any version can read.
struct SyncOrderHeader: Codable, Equatable {
    var needs: Int, id: String, device: String, number: Int, touches: [String], undoes: String?, title: String
}

/// An order as it travels.
public struct SyncParcel: Codable, Equatable, Sendable {
    public var id: String, data: Data
    public init(id: String, data: Data) { self.id = id; self.data = data }
    init(_ order: SyncOrder) throws { id = order.id; data = try SyncCoding.encode(order) }
}

/// The gestures of the phone that need more than one change.
public enum SyncGesture {
    /// Ends the session; what was left undone in its block goes back to the list for today.
    public static func finish(_ work: SyncWork, at now: Date, in picture: SyncPicture, today: String) -> [SyncOp] {
        guard let id = work.block else { return [] }
        let open = picture.blocks.first { $0.id == id }?.tasks.filter { !$0.done } ?? []
        return [.finishWork(block: id, title: work.title, since: work.since, at: now)] + open.compactMap { dueToday($0.id, picture, today) }
    }
    private static func dueToday(_ id: String, _ picture: SyncPicture, _ today: String) -> SyncOp? {
        guard let task = picture.tasks.first(where: { $0.id == id }), task.due?.day != today else { return nil }
        return .setDue(task: id, from: task.due, to: SyncDue(day: today))
    }
}
