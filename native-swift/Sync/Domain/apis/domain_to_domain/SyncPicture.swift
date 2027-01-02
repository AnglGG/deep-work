import Foundation

/// The version this build speaks. A photo or an order says the oldest version able to read it (`needs`); raise this only
/// when an old build would misread a new value. A new optional field needs no new version.
public enum SyncVersion { public static let current = 1 }

/// A day («yyyy-MM-dd») and an optional local time («HH:mm»), as tasks keep them.
public struct SyncDue: Codable, Hashable, Sendable {
    public var day: String
    public var time: String?
    public init(day: String, time: String? = nil) { self.day = day; self.time = time }
}

/// When something happens, to the second: both devices compare the same value after a trip through JSON.
public struct SyncSpan: Codable, Hashable, Sendable {
    private var from: Int, to: Int
    public init(start: Date, end: Date) { from = SyncSpan.second(start); to = SyncSpan.second(end) }
    public var start: Date { Date(timeIntervalSince1970: TimeInterval(from)) }
    public var end: Date { Date(timeIntervalSince1970: TimeInterval(to)) }
    public var duration: TimeInterval { TimeInterval(to - from) }
    static func second(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded()) }
}

public struct SyncTask: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var project: String
    public var due: SyncDue?
    /// 1 is the most urgent, 4 none.
    public var priority: Int
    /// The Mac only sends open tasks; true while a completion made here waits for its answer.
    public var done: Bool
    /// It waits in a block beyond the days of the photo, so it is not in the list.
    public var later: Bool
    /// What «Abrir» opens: a web page or a mail message (`http`, `https`, `message`). Files of the Mac are not sent.
    public var link: String?
    /// Its origin repeats it and refuses another day: a block taken elsewhere leaves it where it is.
    public var repeats: Bool?
    /// Where the task lives: «todoist», «notion» or «reminders». Optional for older photos.
    public var origin: String?
    /// Of nobody's (`SyncPicture.free`): whether it waits in its board's Backlog, what its page says and where it is.
    public var backlog: Bool?, about: String?, page: String?
    /// Where it stands (`TaskBucket`: «next», «doing», «waiting», «dated», «someday»), and the minutes worked on it, unless it is in the block under way. nil: the Mac is older.
    public var bucket: String?, worked: Int?
    public init(id: String, title: String, project: String = "", due: SyncDue? = nil, priority: Int = 4, done: Bool = false, later: Bool = false, link: String? = nil, repeats: Bool? = nil, origin: String? = nil) {
        self.link = link; self.repeats = repeats; self.origin = origin
        self.id = id; self.title = title; self.project = project; self.due = due; self.priority = priority; self.done = done; self.later = later
    }
}

/// A task inside a block, with its title: a done task is no longer among the open ones.
public struct SyncBlockTask: Codable, Hashable, Sendable, Identifiable {
    public var id: String, title: String, done: Bool
    public init(id: String, title: String, done: Bool = false) { self.id = id; self.title = title; self.done = done }
}

public struct SyncBlock: Codable, Hashable, Sendable, Identifiable {
    /// Stable: a block made on the phone keeps the id the phone gave it.
    public var id: String
    public var title: String
    public var project: String
    public var span: SyncSpan
    /// Ángel's own block (coloured, measured). False: an event or a meeting (grey, never moves).
    public var own: Bool
    /// The Mac may change its hours.
    public var movable: Bool
    /// Seconds worked in it, without the stretch under way.
    public var worked: Int
    /// When its work ended, once it is finished.
    public var workedUntil: Date?
    public var stretches: [SyncStretch]?
    public var measuredStart: Date?
    public var pauses: [SyncPause]?
    public var finished: Bool
    public var tasks: [SyncBlockTask]
    /// «Unirse»: the meeting's video call (`https`).
    public var meet: String?
    public init(id: String, title: String, project: String = "", span: SyncSpan, own: Bool = true, movable: Bool? = nil,
                worked: Int = 0, workedUntil: Date? = nil, finished: Bool = false, tasks: [SyncBlockTask] = [], meet: String? = nil) {
        self.meet = meet
        self.id = id; self.title = title; self.project = project; self.span = span; self.own = own; self.movable = movable ?? own
        self.worked = worked; self.workedUntil = workedUntil.map(syncSecond); self.finished = finished; self.tasks = tasks
    }
    /// Where it stops taking time: finished early, the rest of its hour is free again.
    public var busyUntil: Date { finished ? min(span.end, max(span.start, workedUntil ?? span.end)) : span.end }
}

/// The session under way (one at a time).
public struct SyncWork: Codable, Hashable, Sendable {
    /// The block it belongs to; a session started on the Mac without one has an id of its own, that pausing and ending accept.
    public var block: String?
    public var title: String
    /// Start of the stretch under way; nil while paused.
    public var since: Date?
    /// Seconds worked before `since`.
    public var done: Int
    /// Seconds it is meant to last; nil: it only counts up.
    public var target: Int?
    public init(block: String?, title: String, since: Date?, done: Int = 0, target: Int?) {
        self.block = block; self.title = title; self.since = since.map(syncSecond); self.done = done; self.target = target
    }
    public var running: Bool { since != nil }
    public func elapsed(at now: Date) -> TimeInterval { TimeInterval(done) + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0) }
    /// The countdown; negative once past its time, nil when it only counts up.
    public func remaining(at now: Date) -> TimeInterval? { target.map { TimeInterval($0) - elapsed(at: now) } }
}

/// «Que no se te olvide»: a birthday, a renewal, an all-day event, a delivery.
public struct SyncReminder: Codable, Hashable, Sendable, Identifiable {
    public var id: String, title: String, due: SyncDue, yearly: Bool
    /// The last day of one that takes several («Ana», from the 4th to the 6th).
    public var until: String?
    /// A plan: one of his own in the calendar, that may hold what has to be done for it. nil: somebody else's, or an older Mac.
    public var tasks: [SyncBlockTask]?
    public init(id: String, title: String, due: SyncDue, yearly: Bool = false, until: String? = nil, tasks: [SyncBlockTask]? = nil) {
        self.id = id; self.title = title; self.due = due; self.yearly = yearly; self.until = until; self.tasks = tasks
    }
}

/// A task done, and when.
public struct SyncDone: Codable, Hashable, Sendable, Identifiable {
    public var id: String, title: String, project: String, at: Date
    /// So it comes back to its place in the list if it is reopened.
    public var due: SyncDue?, priority: Int
    public init(id: String, title: String, project: String = "", at: Date, due: SyncDue? = nil, priority: Int = 4) {
        self.id = id; self.title = title; self.project = project; self.at = syncSecond(at); self.due = due; self.priority = priority
    }
}
/// The notice of a block the Mac keeps for itself: the iPhone, that gives them all on the hour, holds its own two minutes, or less before a meeting. It names the hour the block had: moved,
/// it says nothing about it.
public struct SyncAlert: Codable, Hashable, Sendable {
    public var block: String, start: Date
    /// The Mac has shown it and he was there, touching it, afterwards: the iPhone takes its own away.
    public var given: Bool
    /// On the Mac's screen since then, later than its hour (a session ended): the iPhone holds its own from here. An older one does not know, and speaks too.
    public var since: Date?
    public init(block: String, start: Date, given: Bool = false) { self.block = block; self.start = syncSecond(start); self.given = given }
}
/// The address and the key of who reads what he says (`integrations/entender`).
public struct SyncReader: Codable, Hashable, Sendable {
    public var url: String, key: String
    public init(url: String, key: String) { self.url = url; self.key = key }
}
/// A day as somebody read it, to act on it only if it is still so.
public struct SyncReading: Codable, Hashable, Sendable {
    public var span: SyncSpan, day: String, version: String
}

/// What both screens show. Nothing here that the phone does not show: no notes, guests or origins; of links, only the one
/// «Abrir» opens and the one «Unirse» joins.
public struct SyncPicture: Codable, Equatable, Sendable {
    /// The days `blocks` covers: outside it «nothing» means «unknown».
    public var days: SyncSpan
    public var tasks: [SyncTask]
    public var blocks: [SyncBlock]
    public var work: SyncWork?
    public var reminders: [SyncReminder]
    /// Dates still too far to be shown, for the notices that come well before them. nil: a Mac that does not send them.
    public var further: [SyncReminder]?
    /// What he answered to them, kept for the phone. nil: a Mac that would not know what to do with an answer.
    public var answers: [String: String]?
    /// This Mac makes a task that comes back. nil: one from before, that would make it once and say nothing.
    public var repeats: Bool?
    /// Done today, in the order it was done. `completeTask(done: false)` reopens one.
    public var doneToday: [SyncDone]
    /// nil: none, or a Mac that does not know of them.
    public var alerts: [SyncAlert]?
    /// Where what he says is read, for the phone to ask by itself: the Mac may be asleep. nil: nowhere, or an older Mac.
    public var reader: SyncReader?
    /// «Sin asignar»: nobody's of the boards he shares, that he may take. nil: none is shared, or a Mac that would not know how to take one.
    public var free: [SyncTask]?
    public init(days: SyncSpan, tasks: [SyncTask] = [], blocks: [SyncBlock] = [], work: SyncWork? = nil, reminders: [SyncReminder] = [],
                doneToday: [SyncDone] = [], alerts: [SyncAlert]? = nil, further: [SyncReminder]? = nil, answers: [String: String]? = nil, repeats: Bool? = nil, free: [SyncTask]? = nil) {
        self.free = free; self.repeats = repeats; self.further = further; self.answers = answers; self.doneToday = doneToday; self.alerts = alerts
        self.days = days; self.tasks = tasks; self.blocks = blocks; self.work = work; self.reminders = reminders
    }

    /// The state of the day that holds `date`: its blocks (hours, titles, tasks, finished or not), the session under way
    /// and the open tasks due by then. The passing of time alone does not change it.
    public func reading(of date: Date, calendar: Calendar) -> SyncReading {
        let start = calendar.startOfDay(for: date), end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let parts = calendar.dateComponents([.year, .month, .day], from: start)
        return reading(SyncSpan(start: start, end: end), day: String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
    }
    public func reading(_ span: SyncSpan, day: String) -> SyncReading {
        let shown = blocks.filter { $0.span.end > span.start && $0.span.start < span.end }.sorted { $0.id < $1.id }
        var words = [String]()
        for block in shown {
            words += [block.id, block.title, "\(Int(block.span.start.timeIntervalSince1970))", "\(Int(block.span.end.timeIntervalSince1970))", "\(block.movable)", "\(block.finished)"]
            words += block.tasks.map { $0.id + "\($0.done)" }
        }
        if let work, shown.contains(where: { $0.id == work.block }) { words += ["work", work.block ?? "", "\(work.running)"] }
        words += tasks.filter { !$0.done && $0.due.map { $0.day <= day } == true }.map { $0.id + " " + $0.due!.day + " " + ($0.due!.time ?? "") }.sorted()
        // FNV-1a: the same in every process and device, unlike `hashValue`.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in words.joined(separator: "\u{1f}").utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return SyncReading(span: span, day: day, version: String(hash, radix: 36))
    }

    /// The list: open tasks that are in no block still ahead. Overdue, today, upcoming, no date; same day, by priority.
    public func list(now: Date) -> [SyncTask] {
        let placed = Set(blocks.filter { !$0.finished && $0.span.end > now }.flatMap { $0.tasks.map(\.id) })
        return tasks.enumerated().filter { !$0.element.done && !$0.element.later && !placed.contains($0.element.id) }.sorted { a, b in
            func key(_ x: (offset: Int, element: SyncTask)) -> (String, Int, String, Int) {
                (x.element.due?.day ?? "9999", x.element.priority, x.element.due?.time ?? "99", x.offset)
            }
            return key(a) < key(b)
        }.map(\.element)
    }
}

/// How one order ended on the Mac.
public enum SyncOutcome: Codable, Hashable, Sendable {
    /// Applied, or already so.
    case done
    /// Not applied: the same thing was changed on the Mac meanwhile. The Mac's value stays; the text says which.
    case conflict(String)
    /// Not applied, and why.
    case refused(String)
    public var reason: String? { switch self { case .done: nil; case let .conflict(text), let .refused(text): text } }
}

public struct SyncAnswer: Codable, Equatable, Sendable {
    public var order: String
    /// The queue (client) the order came from.
    public var device: String
    public var outcome: SyncOutcome
    /// Refused by Google or Todoist after it was given as done: `title` says what it was about.
    public var late: Bool
    public var title: String
    public init(order: String, device: String, outcome: SyncOutcome, late: Bool = false, title: String = "") {
        self.order = order; self.device = device; self.outcome = outcome; self.late = late; self.title = title
    }
}

/// What the Mac publishes: the picture and, inseparable from it, the orders it already includes. That is what lets the
/// phone stop drawing an order on top exactly when the picture carries it: never twice, never missing.
public struct SyncPhoto: Codable, Equatable, Sendable {
    public var needs: Int
    /// The Mac's log this photo comes from (when it was created) and its number within it. Only photos of the same Mac are
    /// compared: no clock of the phone takes part.
    public var log: Int, number: Int
    public var takenAt: Date
    public var picture: SyncPicture
    /// Every order whose record is still in transit, answered.
    public var answers: [SyncAnswer]
    /// Orders the Mac has but cannot apply yet, and why («Actualiza Deep Work en el Mac»).
    public var waiting: [String: String]
    public init(needs: Int = 1, log: Int, number: Int, takenAt: Date, picture: SyncPicture, answers: [SyncAnswer] = [], waiting: [String: String] = [:]) {
        self.needs = needs; self.log = log; self.number = number; self.takenAt = syncSecond(takenAt)
        self.picture = picture; self.answers = answers; self.waiting = waiting
    }
    func isNewer(than other: SyncPhoto?) -> Bool { other.map { (log, number) > ($0.log, $0.number) } ?? true }
}

func syncSecond(_ date: Date) -> Date { Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded()) }

public enum SyncCoding {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .secondsSince1970; encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    public static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: data)
    }
}

public struct SyncPause: Codable, Hashable, Sendable {
    public var start: Date, end: Date?, name: String?
    public init(start: Date, end: Date?, name: String?) {
        self.start = syncSecond(start); self.end = end.map(syncSecond); self.name = name
    }
}

public struct SyncStretch: Codable, Hashable, Sendable {
    public var session: String
    public var index: Int
    public var start: Date
    public var end: Date?
    public init(session: String, index: Int, start: Date, end: Date?) {
        self.session = session; self.index = index; self.start = start; self.end = end
    }
}
