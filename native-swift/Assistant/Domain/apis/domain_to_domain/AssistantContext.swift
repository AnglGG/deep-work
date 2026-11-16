import Foundation

// Plain inputs the composition gathers from Tasks, Calendar, Activity and History.
// Some carry data that must never reach the AI (task notes, window titles): the builders drop it.

public struct AssistantTask: Equatable, Sendable {
    public var id: String, title: String, project: String, source: String
    /// Day in the origin (yyyy-MM-dd); nil means the task is in the inbox.
    public var day: String?
    public var due: String?
    public var estimateMinutes: Int?
    /// The time of day set in the origin («17:30»); nil when the task only has a day.
    public var time: String?
    public var done: Bool
    public var postponedCount: Int
    public var notes: String
    /// When a done task was closed in its origin (Todoist `completed_at`), when known.
    public var completedAt: Date?
    public init(id: String, title: String, project: String, source: String, day: String?, due: String? = nil,
                estimateMinutes: Int? = nil, time: String? = nil, done: Bool = false, postponedCount: Int = 0, notes: String = "",
                completedAt: Date? = nil) {
        self.id = id; self.title = title; self.project = project; self.source = source; self.day = day
        self.due = due; self.estimateMinutes = estimateMinutes; self.time = time; self.done = done
        self.postponedCount = postponedCount; self.notes = notes; self.completedAt = completedAt
    }
}

public struct AssistantBlock: Equatable, Sendable {
    public var id: String, taskID: String?, title: String, start: Date, end: Date
    public var deep: Bool
    /// Created by Deep Work (only those can be moved or removed by a proposal).
    public var own: Bool
    public var realMinutes: Int, iphoneMinutes: Int
    /// What is already noted in the block: the ids under «Tareas hechas» and the lines under «Trabajo hecho».
    public var doneTaskIDs: [String], work: [String]
    /// From the start of its first session to the end of its last (now while one runs); nil when none started.
    public var session: DateInterval?
    public init(id: String, taskID: String?, title: String, start: Date, end: Date, deep: Bool, own: Bool,
                realMinutes: Int = 0, iphoneMinutes: Int = 0, doneTaskIDs: [String] = [], work: [String] = [],
                session: DateInterval? = nil) {
        self.id = id; self.taskID = taskID; self.title = title; self.start = start; self.end = end
        self.deep = deep; self.own = own; self.realMinutes = realMinutes; self.iphoneMinutes = iphoneMinutes
        self.doneTaskIDs = doneTaskIDs; self.work = work; self.session = session
    }
}

/// A calendar event or a routine occurrence: never changed by a proposal.
public struct AssistantSlot: Equatable, Sendable {
    public var id: String, title: String, start: Date, end: Date
    public init(id: String, title: String, start: Date, end: Date) {
        self.id = id; self.title = title; self.start = start; self.end = end
    }
}

public struct AssistantAppInterval: Equatable, Sendable {
    public enum Device: String, Codable, Sendable { case mac, iphone }
    public var device: Device, app: String, start: Date, end: Date
    public var windowTitle: String?
    public init(device: Device, app: String, start: Date, end: Date, windowTitle: String? = nil) {
        self.device = device; self.app = app; self.start = start; self.end = end; self.windowTitle = windowTitle
    }
}

public struct AssistantHourMinutes: Codable, Equatable, Sendable {
    public var hour: Int, minutes: Int
    public init(hour: Int, minutes: Int) { self.hour = hour; self.minutes = minutes }
}

public struct AssistantPeriod: Equatable, Sendable {
    public var label: String, start: Date, end: Date
    public var deepPlannedMinutes: Int, deepRealMinutes: Int, shallowRealMinutes: Int
    public var tasksDone: Int, iphoneMinutes: Int
    public var projectMinutes: [String: Int]
    public var iphoneByHour: [AssistantHourMinutes]
    public init(label: String, start: Date, end: Date, deepPlannedMinutes: Int, deepRealMinutes: Int,
                shallowRealMinutes: Int, tasksDone: Int, iphoneMinutes: Int, projectMinutes: [String: Int],
                iphoneByHour: [AssistantHourMinutes]) {
        self.label = label; self.start = start; self.end = end; self.deepPlannedMinutes = deepPlannedMinutes
        self.deepRealMinutes = deepRealMinutes; self.shallowRealMinutes = shallowRealMinutes
        self.tasksDone = tasksDone; self.iphoneMinutes = iphoneMinutes; self.projectMinutes = projectMinutes
        self.iphoneByHour = iphoneByHour
    }
}

/// A note Ángel keeps for planning (the Organizador's instructions, a scope's ACTIVE.md): plain text from a file he chose.
public struct AssistantNote: Equatable, Sendable {
    public var scope: String, text: String
    public init(scope: String, text: String) { self.scope = scope; self.text = text }
}

/// A meeting summary (Notion «Reuniones»): its title, its day (yyyy-MM-dd) and the summary as plain text.
public struct AssistantMeeting: Equatable, Sendable {
    public var title: String, day: String, text: String
    public init(title: String, day: String, text: String) { self.title = title; self.day = day; self.text = text }
}

/// A T3 Code conversation Ángel worked in: its title and project, when he wrote in it, what he wrote (his own
/// messages only, newest last) and the start of the agent's last answer (what came out of it), when there is one.
public struct AssistantThread: Equatable, Sendable {
    public var title: String, project: String, first: Date, last: Date
    public var messages: [String]
    public var result: String?
    public init(title: String, project: String, first: Date, last: Date, messages: [String], result: String? = nil) {
        self.title = title; self.project = project; self.first = first; self.last = last; self.messages = messages
        self.result = result
    }
}

public struct AssistantInput: Sendable {
    public var now: Date
    public var timeZone: TimeZone
    public var tasks: [AssistantTask] = []
    public var blocks: [AssistantBlock] = []
    public var events: [AssistantSlot] = []
    public var routines: [AssistantSlot] = []
    /// Deep real minutes per hour of day over the last 3 weeks (totals, no apps).
    public var deepRealByHour: [AssistantHourMinutes] = []
    /// The deep sessions behind `deepRealByHour` and the days they were on (how much it can be trusted).
    public var deepSessions = 0, deepDays = 0
    /// Minutes planned and worked per task over the last weeks (for how far plans run over).
    public var taskWork: [AssistantTaskWork] = []
    public var appIntervals: [AssistantAppInterval] = []
    public var freeSlots: [DateInterval] = []
    /// The current week or month first, then the previous ones.
    public var periods: [AssistantPeriod] = []
    /// Only the free chat receives these.
    public var notes: [AssistantNote] = []
    public var meetings: [AssistantMeeting] = []
    /// T3 Code conversations (free chat and closing the day).
    public var threads: [AssistantThread] = []
    public init(now: Date, timeZone: TimeZone = .current) { self.now = now; self.timeZone = timeZone }
}

/// Exactly what one flow sends to the AI, per «Qué recibe la IA» in docs/ORGANIZER-VERIFICATION.md.
/// Absent sections are omitted from the JSON.
public struct AssistantContext: Encodable, Equatable, Sendable {
    public struct PlannedTask: Encodable, Equatable, Sendable {
        public let id: String, title: String, project: String, source: String
        public let day: String?, due: String?, estimateMinutes: Int?, overdue: Bool
        /// The time of day set in the origin («17:30»), when it has one.
        public var time: String? = nil
    }
    public struct InboxTask: Encodable, Equatable, Sendable {
        public let id: String, title: String, project: String, source: String, postponedCount: Int
    }
    /// A task already done that Deep Work still knows (it can be reopened).
    public struct DoneTask: Encodable, Equatable, Sendable {
        public let id: String, title: String, project: String, source: String
        public var completedAt: String? = nil
    }
    public struct Thread: Encodable, Equatable, Sendable {
        public let title: String, project: String, start: String, end: String, messages: [String]
        /// The start of the agent's last answer: what was done or decided.
        public var result: String? = nil
    }
    /// Caps for T3 Code: the threads with the latest activity, the last messages of each, each message's start.
    public static let threadCount = 25, threadMessages = 6, threadMessageLimit = 280, threadResultLimit = 400
    /// How many done tasks the free chat receives.
    public static let doneCount = 30
    public struct Block: Encodable, Equatable, Sendable {
        public let id: String, taskID: String?, title: String, start: String, end: String, kind: String, own: Bool
        public let realMinutes: Int?, iphoneMinutes: Int?
        /// Already noted in the block (absent when nothing is).
        public var doneTaskIDs: [String]? = nil, work: [String]? = nil
    }
    public struct Slot: Encodable, Equatable, Sendable {
        public let id: String, title: String, start: String, end: String
    }
    public struct Interval: Encodable, Equatable, Sendable { public let start: String, end: String }
    public struct AppUse: Encodable, Equatable, Sendable {
        public let device: AssistantAppInterval.Device, app: String, start: String, end: String
    }
    public struct Note: Encodable, Equatable, Sendable { public let scope: String, text: String }
    public struct Meeting: Encodable, Equatable, Sendable { public let title: String, day: String, text: String }
    /// Caps that keep one turn small: a note keeps its start (the newest entries come first), a meeting its start.
    public static let noteLimit = 20_000, meetingLimit = 6_000, meetingCount = 10, meetingDays = 14

    public struct Period: Encodable, Equatable, Sendable {
        public let label: String, start: String, end: String
        public let deepPlannedMinutes: Int, deepRealMinutes: Int, shallowRealMinutes: Int
        public let tasksDone: Int, iphoneMinutes: Int
        public let projectMinutes: [String: Int], iphoneByHour: [AssistantHourMinutes]
    }

    public let flow: AssistantFlow
    public private(set) var day: String?
    public private(set) var tasks: [PlannedTask]?
    public private(set) var inbox: [InboxTask]?
    public private(set) var done: [DoneTask]?
    public private(set) var blocks: [Block]?
    public private(set) var events: [Slot]?
    public private(set) var routines: [Slot]?
    public private(set) var deepRealByHour: [AssistantHourMinutes]?
    /// Ángel's real focus hours, when there are enough sessions to say.
    public private(set) var focusHours: FocusHours?
    /// How far his plans run over per project, when enough tasks are finished.
    public private(set) var estimateDrift: [EstimateDrift]?
    public private(set) var appIntervals: [AppUse]?
    public private(set) var freeSlots: [Interval]?
    public private(set) var periods: [Period]?
    public private(set) var notes: [Note]?
    public private(set) var meetings: [Meeting]?
    public private(set) var threads: [Thread]?
    /// Where a proposed time can be checked against everything it could overlap (not sent to the AI): the target
    /// day for planning flows, the received free slots for the inbox, nothing for the others.
    private(set) var coverage: [DateInterval] = []
    /// When the context was built (not sent): blocks that already started are never freed by a change of day.
    private(set) var now: Date = .distantPast
    /// The input's time zone (not sent): the prompt states `now` in it.
    private(set) var timeZone: TimeZone = .current
    /// Sessions of the planned day's blocks by block id (not sent): a started block stays where it is, and a session
    /// that runs past its block pushes what comes after it.
    private(set) var sessions: [String: DateInterval] = [:]

    /// `period` is the span a history question asks about; other flows ignore it.
    public init(flow: AssistantFlow, input: AssistantInput, period: DateInterval? = nil) {
        self.flow = flow
        now = input.now; timeZone = input.timeZone
        let build = ContextBuilder(input: input)
        let focus = FocusHours.compute(input.deepRealByHour, sessions: input.deepSessions, days: input.deepDays)
        let drift = EstimateDrift.compute(tasks: input.tasks, work: input.taskWork)
        switch flow {
        case .organizeTomorrow, .replan:
            let range = build.dayRange(offset: flow == .replan ? 0 : 1), target = build.dayString(range.start)
            day = target
            tasks = build.tasks(upTo: target)
            blocks = build.blocks(in: range, real: false)
            events = build.slots(input.events, in: range)
            routines = build.slots(input.routines, in: range)
            deepRealByHour = input.deepRealByHour
            coverage = [range]
            sessions = Dictionary(input.blocks.compactMap { block in block.session.map { (block.id, $0) } }, uniquingKeysWith: { first, _ in first })
        case .closeDay:
            let range = build.workdayRange(offset: 0)
            day = build.workday
            tasks = build.tasks(upTo: build.workday)
            done = build.done(since: range.start)
            blocks = build.blocks(in: range, real: true)
            appIntervals = build.appIntervals(in: range)
            threads = build.threads(in: range)
        case .inbox:
            inbox = input.tasks.filter { $0.day == nil && !$0.done }.map {
                InboxTask(id: $0.id, title: $0.title, project: $0.project, source: $0.source,
                          postponedCount: $0.postponedCount)
            }
            let free = build.freeSlotsThisWeek()
            freeSlots = free.map { AssistantContext.Interval(start: build.format.string(from: $0.start),
                                                             end: build.format.string(from: $0.end)) }
            coverage = free
        case .review:
            periods = input.periods.prefix(4).map(build.period)
        case .question:
            periods = input.periods.filter { value in
                period.map { value.start >= $0.start && value.end <= $0.end } ?? false
            }.map(build.period)
        case .chat:
            // Today to a week ahead (tasks, blocks with what was done, events, routines, free slots), today's app
            // use and the last weeks' totals.
            // Ángel's day runs until 5:00: just after midnight «hoy» is still the day he is closing.
            let range = DateInterval(start: build.workdayRange(offset: 0).start, end: build.dayRange(offset: 7).end)
            day = build.workday
            tasks = build.tasks(upTo: build.dayString(build.dayRange(offset: 7).start))
            inbox = input.tasks.filter { $0.day == nil && $0.due == nil && !$0.done }.map {
                InboxTask(id: $0.id, title: $0.title, project: $0.project, source: $0.source,
                          postponedCount: $0.postponedCount)
            }
            done = build.done(since: nil)
            blocks = build.blocks(in: range, real: true)
            events = build.slots(input.events, in: range)
            routines = build.slots(input.routines, in: range)
            deepRealByHour = input.deepRealByHour
            appIntervals = build.appIntervals(in: build.workdayRange(offset: 0))
            threads = build.threads(in: DateInterval(start: build.workdayRange(offset: -1).start, end: build.workdayRange(offset: 0).end))
            let free = build.freeSlotsThisWeek()
            freeSlots = free.map { AssistantContext.Interval(start: build.format.string(from: $0.start),
                                                             end: build.format.string(from: $0.end)) }
            periods = input.periods.prefix(5).map(build.period)
            notes = build.notes()
            meetings = build.meetings()
            coverage = [range]
        }
        // Planning flows use the focus hours; every flow but the inbox and history questions sees how plans run over.
        if [.organizeTomorrow, .replan, .chat].contains(flow) { focusHours = focus }
        if ![.inbox, .question].contains(flow), !drift.isEmpty { estimateDrift = drift }
    }

    enum CodingKeys: String, CodingKey {
        case flow, day, tasks, inbox, done, blocks, events, routines, deepRealByHour, appIntervals, freeSlots, periods, notes, meetings
        case threads, focusHours, estimateDrift
    }

    public func json() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "{}" }
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }

    /// «2026-11-09T14:00:00+01:00»: the moment the context was built, as the AI must read «ahora».
    var nowText: String {
        let format = ISO8601DateFormatter(); format.timeZone = timeZone
        return format.string(from: now)
    }

    // Ids and intervals a proposal may refer to.
    var taskIDs: Set<String> { Set((tasks ?? []).map(\.id) + (inbox ?? []).map(\.id) + (done ?? []).map(\.id)) }
    var blockByID: [String: Block] {
        Dictionary((blocks ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
    var fixedSlots: [Slot] { (events ?? []) + (routines ?? []) }
}

private struct ContextBuilder {
    let input: AssistantInput
    let calendar: Calendar
    let format = ISO8601DateFormatter()
    let todayStart: Date
    var today: String { dayString(todayStart) }
    /// Ángel's day runs until this hour: before it, his «hoy» is still the calendar day before.
    static let workdayEndHour = 5
    let workdayStart: Date
    var workday: String { dayString(workdayStart) }

    init(input: AssistantInput) {
        self.input = input
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = input.timeZone
        self.calendar = calendar
        todayStart = calendar.startOfDay(for: input.now)
        // Local 5:00, not five elapsed hours: a time change at night must not move where the day ends.
        let cutoff = Self.fiveOClock(of: todayStart, calendar)
        workdayStart = input.now < cutoff ? (calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart) : todayStart
        format.timeZone = input.timeZone
    }

    func dayString(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func dayRange(offset: Int) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: offset, to: todayStart) ?? todayStart
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start)
    }

    /// The calendar day plus its night, up to 5:00 of the next one.
    func workdayRange(offset: Int) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: offset, to: workdayStart) ?? workdayStart
        let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return DateInterval(start: start, end: Self.fiveOClock(of: next, calendar))
    }

    /// The local `workdayEndHour` of `day` (the next valid time if a clock change skips it).
    static func fiveOClock(of day: Date, _ calendar: Calendar) -> Date {
        calendar.date(bySettingHour: workdayEndHour, minute: 0, second: 0, of: day, matchingPolicy: .nextTime)
            ?? day.addingTimeInterval(TimeInterval(workdayEndHour * 3600))
    }

    /// Done tasks, latest closed first (unknown times last); `since` keeps only those closed from then on.
    func done(since: Date?) -> [AssistantContext.DoneTask]? {
        let values = input.tasks.filter { task in
            guard task.done else { return false }
            guard let since else { return true }
            return task.completedAt.map { $0 >= since } ?? false
        }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .prefix(AssistantContext.doneCount).map {
                AssistantContext.DoneTask(id: $0.id, title: $0.title, project: $0.project, source: $0.source,
                                          completedAt: $0.completedAt.map(format.string(from:)))
            }
        return values.isEmpty && since != nil ? nil : Array(values)
    }

    /// T3 Code threads Ángel wrote in during `range`, latest activity first.
    func threads(in range: DateInterval) -> [AssistantContext.Thread]? {
        let values = input.threads.filter { overlaps($0.first, $0.last, range) || range.contains($0.last) }
            .sorted { $0.last > $1.last }.prefix(AssistantContext.threadCount)
            .map { AssistantContext.Thread(title: $0.title, project: $0.project, start: format.string(from: $0.first),
                                           end: format.string(from: $0.last),
                                           messages: $0.messages.suffix(AssistantContext.threadMessages)
                                               .map { Self.cut($0, AssistantContext.threadMessageLimit) },
                                           result: $0.result.map { Self.cut($0, AssistantContext.threadResultLimit) }) }
        return values.isEmpty ? nil : Array(values)
    }

    func overlaps(_ start: Date, _ end: Date, _ range: DateInterval) -> Bool { start < range.end && end > range.start }

    /// Pending tasks planned or due up to `target`, overdue ones included and marked.
    func tasks(upTo target: String) -> [AssistantContext.PlannedTask] {
        input.tasks.filter { task in
            guard !task.done else { return false }
            if let day = task.day, day <= target { return true }
            return task.due.map { $0 <= target } ?? false
        }.map { task in
            let overdue = (task.day.map { $0 < today } ?? false) || (task.due.map { $0 < today } ?? false)
            return AssistantContext.PlannedTask(id: task.id, title: task.title, project: task.project,
                                                source: task.source, day: task.day, due: task.due,
                                                estimateMinutes: task.estimateMinutes, overdue: overdue, time: task.time)
        }
    }

    func blocks(in range: DateInterval, real: Bool) -> [AssistantContext.Block] {
        input.blocks.filter { overlaps($0.start, $0.end, range) }.map {
            AssistantContext.Block(id: $0.id, taskID: $0.taskID, title: $0.title, start: format.string(from: $0.start),
                                   end: format.string(from: $0.end), kind: $0.deep ? "deep" : "shallow", own: $0.own,
                                   realMinutes: real ? $0.realMinutes : nil,
                                   iphoneMinutes: real ? $0.iphoneMinutes : nil,
                                   doneTaskIDs: $0.doneTaskIDs.isEmpty ? nil : $0.doneTaskIDs, work: $0.work.isEmpty ? nil : $0.work)
        }
    }

    func slots(_ values: [AssistantSlot], in range: DateInterval) -> [AssistantContext.Slot] {
        values.filter { overlaps($0.start, $0.end, range) }.map {
            AssistantContext.Slot(id: $0.id, title: $0.title, start: format.string(from: $0.start),
                                  end: format.string(from: $0.end))
        }
    }

    func appIntervals(in range: DateInterval) -> [AssistantContext.AppUse] {
        input.appIntervals.filter { overlaps($0.start, $0.end, range) }.map {
            AssistantContext.AppUse(device: $0.device, app: $0.app, start: format.string(from: $0.start),
                                    end: format.string(from: $0.end))
        }
    }

    func freeSlotsThisWeek() -> [DateInterval] {
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: todayStart) ?? input.now
        let week = DateInterval(start: input.now, end: max(weekEnd, input.now))
        return input.freeSlots.filter { overlaps($0.start, $0.end, week) }
    }

    static func cut(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "\n…[recortado]"
    }

    /// Absent (not empty) when there is nothing, like every other section.
    func notes() -> [AssistantContext.Note]? {
        let values = input.notes.filter { !$0.text.isEmpty }
            .map { AssistantContext.Note(scope: $0.scope, text: Self.cut($0.text, AssistantContext.noteLimit)) }
        return values.isEmpty ? nil : values
    }

    /// The last two weeks' meetings up to today, newest first.
    func meetings() -> [AssistantContext.Meeting]? {
        let from = dayString(calendar.date(byAdding: .day, value: -AssistantContext.meetingDays, to: todayStart) ?? todayStart)
        let values = input.meetings.filter { $0.day >= from && $0.day <= today }.sorted { $0.day > $1.day }
            .prefix(AssistantContext.meetingCount)
            .map { AssistantContext.Meeting(title: $0.title, day: $0.day, text: Self.cut($0.text, AssistantContext.meetingLimit)) }
        return values.isEmpty ? nil : Array(values)
    }

    func period(_ value: AssistantPeriod) -> AssistantContext.Period {
        AssistantContext.Period(label: value.label, start: format.string(from: value.start),
                                end: format.string(from: value.end), deepPlannedMinutes: value.deepPlannedMinutes,
                                deepRealMinutes: value.deepRealMinutes, shallowRealMinutes: value.shallowRealMinutes,
                                tasksDone: value.tasksDone, iphoneMinutes: value.iphoneMinutes,
                                projectMinutes: value.projectMinutes, iphoneByHour: value.iphoneByHour)
    }
}
