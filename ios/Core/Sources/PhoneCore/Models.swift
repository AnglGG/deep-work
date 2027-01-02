import CaptureDomain
import Foundation
import TasksDomain

/// A local calendar day, stored as "yyyy-MM-dd" (the same format as `TaskDue` on the Mac).
public struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var year: Int, month: Int, day: Int
    public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }
    public init(_ date: Date, _ calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }
    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }
    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public func start(_ calendar: Calendar) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }
    public func end(_ calendar: Calendar) -> Date { adding(1, calendar).start(calendar) }
    public func at(minutes: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: minutes / 60, minute: minutes % 60))!
    }
    public func adding(_ days: Int, _ calendar: Calendar) -> Day {
        Day(calendar.date(byAdding: .day, value: days, to: start(calendar))!, calendar)
    }
    public func days(since other: Day, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: other.start(calendar), to: start(calendar)).day!
    }
    /// 1 is Monday, 7 is Sunday.
    public func weekday(_ calendar: Calendar) -> Int { (calendar.component(.weekday, from: start(calendar)) + 5) % 7 + 1 }
    public func monday(_ calendar: Calendar) -> Day { adding(1 - weekday(calendar), calendar) }
    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        guard let day = Day(text) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: text) }
        self = day
    }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(description) }
}

public struct TaskEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var project: String
    public var due: Day?
    /// 1 (most urgent) … 3; nil: none.
    public var priority: Int?
    public var done: Bool
    /// The page it came from.
    public var link: URL?
    /// Todoist repeats it and would refuse another day.
    public var repeats: Bool?
    /// How often, for one made here (`TaskRule`): the Mac gives it back only as `repeats`.
    public var rule: String?
    /// The hour of its date, «09:00». Not drawn: it goes back to its origin with the day.
    public var time: String?
    /// Where it lives («todoist», «notion», «reminders»); nil on tasks made locally before the Mac confirms.
    public var origin: String?
    /// Where the Mac says it stands, or he put it here; nil: as its date says (`Agenda.bucket`).
    public var bucket: TaskBucket?
    /// Minutes worked on it, unless it is in the block under way.
    public var worked: Int?
    public init(id: String = UUID().uuidString, title: String, project: String = "", due: Day? = nil, priority: Int? = nil, done: Bool = false, link: URL? = nil, repeats: Bool? = nil, time: String? = nil, origin: String? = nil) {
        self.link = link; self.repeats = repeats; self.time = time; self.origin = origin; self.id = id; self.title = title; self.project = project; self.due = due; self.priority = priority; self.done = done
    }
}

/// A task of a shared board that nobody has: he may take it (`Agenda.take`).
public struct FreeTask: Codable, Hashable, Identifiable, Sendable {
    /// As it will be once it is his.
    public var task: TaskEntry
    /// It waits in its board for somebody to decide to do it.
    public var backlog: Bool
    /// What its page says, and where it is.
    public var about: String?, page: URL?
    public var id: String { task.id }
    public init(task: TaskEntry, backlog: Bool = false, about: String? = nil, page: URL? = nil) { self.task = task; self.backlog = backlog; self.about = about; self.page = page }
}

public struct Pause: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date?
    public var name: String?
    public var register: Bool?
    public init(start: Date, end: Date? = nil) { self.start = start; self.end = end }
}

/// Measured time. Open while `end` is nil.
public struct Work: Codable, Hashable, Sendable {
    public var start: Date
    public var pauses: [Pause]
    public var end: Date?
    /// What the Mac measured, when it knows better than these hours.
    public var counted: TimeInterval?
    /// Under way on the Mac, which goes on counting past its time until he ends it: this clock does not end it.
    public var stretches: [WorkStretch]?
    public var onMac: Bool?
    public init(start: Date, pauses: [Pause] = [], end: Date? = nil, counted: TimeInterval? = nil) {
        self.start = start; self.pauses = pauses; self.end = end; self.counted = counted
    }
}

public struct Block: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var project: String
    public var start: Date
    public var end: Date
    /// From someone else's calendar: grey, and nothing moves it.
    public var isEvent: Bool
    /// Tasks done inside it, in order. A block made from one task has just that one.
    public var tasks: [String]
    public var work: Work?
    /// The call of a meeting.
    public var join: URL?
    public init(id: String = UUID().uuidString, title: String, project: String = "", start: Date, end: Date, isEvent: Bool = false,
                tasks: [String] = [], work: Work? = nil, join: URL? = nil) {
        self.join = join
        self.id = id; self.title = title; self.project = project; self.start = start; self.end = end
        self.isEvent = isEvent; self.tasks = tasks; self.work = work
    }
}

public enum Phase: Equatable, Sendable {
    case event, planned
    /// Its hour has come and nobody pressed start.
    case due
    case running, paused, done
    /// Its hour passed without measuring it.
    case missed
}

extension Block {
    public func phase(at now: Date) -> Phase {
        if isEvent { return .event }
        if let work {
            if work.end != nil { return .done }
            if work.pauses.last.map({ $0.end == nil }) == true { return .paused }
            return now >= end ? .done : .running
        }
        return now < start ? .planned : now < end ? .due : .missed
    }
    public var openPause: Pause? { work?.end == nil ? work?.pauses.last.flatMap { $0.end == nil ? $0 : nil } : nil }
    /// Its call, from five minutes before until it ends.
    public func call(at now: Date) -> URL? { now >= start.addingTimeInterval(-300) && now < end ? join : nil }
    /// Where it ends if it goes on now: a pause pushes the end back.
    public func projectedEnd(at now: Date) -> Date {
        openPause.map { end.addingTimeInterval(max(0, now.timeIntervalSince($0.start))) } ?? end
    }
    /// Time left, frozen while paused.
    public func remaining(at now: Date) -> TimeInterval { max(0, end.timeIntervalSince(openPause?.start ?? now)) }
    /// Measured stretches, without the pauses.
    public func worked(at now: Date) -> [DateInterval] {
        guard let work else { return [] }
        let close = min(work.end ?? now, openPause?.start ?? .distantFuture, work.end == nil ? end : .distantFuture)
        var from = work.start, parts: [DateInterval] = []
        for pause in work.pauses {
            if pause.start > from { parts.append(DateInterval(start: from, end: min(pause.start, max(from, close)))) }
            guard let resumed = pause.end else { return parts }
            from = resumed
        }
        if close > from { parts.append(DateInterval(start: from, end: close)) }
        return parts
    }
    public func workedTime(at now: Date) -> TimeInterval { work?.counted ?? worked(at: now).reduce(0) { $0 + $1.duration } }
}

/// «Que no se te olvide»: birthdays and dates that are not work.
public struct Reminder: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var day: Day
    public var minutes: Int?
    public var yearly: Bool
    /// The last day, if it takes several.
    public var until: Day?
    /// One of his own in the calendar (`isPlan`): what has to be done for it. nil: somebody else's, a birthday, a delivery.
    public var tasks: [String]?
    public init(id: String = UUID().uuidString, title: String, day: Day, minutes: Int? = nil, yearly: Bool = false, until: Day? = nil, tasks: [String]? = nil) {
        self.id = id; self.title = title; self.day = day; self.minutes = minutes; self.yearly = yearly; self.until = until; self.tasks = tasks
    }
    /// An all-day event of Google: it is not done nor taken away from here.
    public var isEvent: Bool { id.hasPrefix("event:") }
    /// The next date from `today`; a one-off keeps its own date even when past.
    public func next(from today: Day, _ calendar: Calendar) -> Day {
        guard yearly else { return day }
        func on(_ year: Int) -> Day {
            let leap = day.month == 2 && day.day == 29 && calendar.range(of: .day, in: .month, for: Day(year: year, month: 2, day: 1).start(calendar))!.count < 29
            return Day(year: year, month: day.month, day: leap ? 28 : day.day)
        }
        return on(today.year) >= today ? on(today.year) : on(today.year + 1)
    }
}

/// The notice of a block the Mac keeps for itself. `given`: he has seen it there. `since`: on its screen from then, later than its hour.
public struct MacNotice: Codable, Hashable, Sendable {
    public var block: String, start: Date, given: Bool
    public var since: Date?
}

/// Everything the phone keeps.
public struct Agenda: Codable, Equatable, Sendable {
    public var version = 1
    public var tasks: [TaskEntry]
    public var blocks: [Block]
    public var reminders: [Reminder]
    /// The file was not there or could not be read, and this began empty: what is missing was not deleted by anybody. `Connection` puts it back.
    public var lost: Bool?
    /// It began empty and the Mac's day has not arrived since: what is missing is not known, so nothing here says «nada» or «libre». Its picture ends it.
    public var alone: Bool?
    /// Whether what the system shows of a running block has to go: another one runs here, or this one does not. Of one that is not here nothing is
    /// known until the Mac's day arrives; `lost` is not enough, it ends with what is first written here.
    public func over(_ block: String, at now: Date) -> Bool {
        if let running = running(at: now) { return running.id != block }
        return self.block(block) != nil || lost != true && alone != true
    }
    /// The file was damaged and `Connection` put back what it knew: since when he has had that before him; far ahead, not yet. It is kept here because the app may be
    /// closed before anybody looks.
    public var recovered: Date?
    /// What Ángel has taken away since the Mac's last picture. Only this is deleted there: something may be missing here for many other reasons.
    public var removed: [String]?
    /// The refusals still to be answered that have been taken out of here already: only once, for the same may be asked for again and taken.
    public var takenBack: [String]?
    /// What the Mac's last picture says of the notices.
    public var mac: [MacNotice]?
    /// The Mac measures something that is no block of the day: until when.
    public var macWorksUntil: Date?
    /// Written here with something that could mean two things, and when he last left it for another day.
    public var unclear: [Unclear]?
    public var later: Date?
    /// Dates that are not shown yet: only for the notices that come before them.
    public var further: [Reminder]?
    /// What he said to those: by the name of one that everybody knows, for good, or by the date.
    public var answers: [String: AheadAnswer]?
    /// «Sin asignar». nil: he shares no board, or the Mac is from before and could not take one.
    public var free: [FreeTask]?
    /// Where what he says whole is read, as the Mac gives it. nil: nowhere; it stays as he said it.
    public var reader: CaptureReader?
    /// The birthdays of his contacts (`Person`), put in each time it is read. nil: not known, and what was said of them stays. Not a key: it is never written.
    public var people: [Reminder]?
    /// All there is in the file. A new one goes here too, or it would be lost on closing the app (`testEverythingButTheContactsIsKept`).
    enum CodingKeys: String, CodingKey, CaseIterable { case version, tasks, blocks, reminders, lost, alone, recovered, removed, takenBack, mac, macWorksUntil, unclear, later, further, answers, free, reader }
    mutating func note(removed id: String) { if removed?.contains(id) != true { removed = (removed ?? []) + [id] } }
    public init(tasks: [TaskEntry] = [], blocks: [Block] = [], reminders: [Reminder] = []) {
        self.tasks = tasks; self.blocks = blocks; self.reminders = reminders
    }
    /// The same to the eye: `removed` is only for the Mac, and `takenBack` for `Connection`.
    public static func == (a: Agenda, b: Agenda) -> Bool { a.version == b.version && a.tasks == b.tasks && a.blocks == b.blocks && a.reminders == b.reminders && a.unclear == b.unclear && a.later == b.later && a.lost == b.lost && a.alone == b.alone && a.recovered == b.recovered && a.mac == b.mac && a.macWorksUntil == b.macWorksUntil && a.further == b.further && a.answers == b.answers && a.free == b.free && a.reader == b.reader }
}

public struct WorkStretch: Codable, Hashable, Sendable {
    public var session: String
    public var index: Int
    public var start: Date
    public var end: Date?
    public init(session: String, index: Int, start: Date, end: Date?) {
        self.session = session; self.index = index; self.start = start; self.end = end
    }
}
