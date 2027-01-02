import Foundation
import CalendarDomain
import PlannerUI
import RoutinesDomain
import Sessions
import SyncDomain
import TasksDomain
import TasksUI

/// The organizer as the iPhone and Claude see it (docs …/SYNC.md): it draws the photo from what the window shows and turns
/// their orders into the organizer's own actions, with the same writes, ledger and rules. It is the only executor: Claude's
/// requests (`OrganizerAssistant`) come through `orders()`. Towards other devices it is off unless the app is
/// signed for iCloud (`DesktopProduction`).
extension DesktopOrganizer {
    /// `transports` by name («icloud», «local»). What it must remember goes in `Organizer/sync/`.
    func startSync(_ transports: [String: SyncTransport]) throws {
        stopSync()
        let sync = try OrganizerSync(self, transports: transports)
        sync.desk.onLate = { [weak self] order, reason in self?.assistant.refusedLate(order, reason) }
        self.sync = sync
        if !transports.isEmpty { sync.start() }
    }
    /// The executor for orders of this Mac, made the first time it is needed; alone, it looks at nothing and publishes nothing.
    func orders() throws -> OrganizerSync {
        if sync == nil { try startSync([:]) }
        return sync!
    }
    func stopSync() { sync?.stop(); sync = nil }
}

@MainActor final class OrganizerSync: SyncHost {
    /// What the calendar cannot say about a block: the id a client gave it, and removed blocks as they were, to bring one
    /// back whole (its notes, colour and guests never leave the Mac).
    struct Memory: Codable, Equatable {
        struct Name: Codable, Equatable { var id: String, start: Date }
        struct Kept: Codable, Equatable { var event: CalendarEvent, tasks: [BlockTask]?, at: Date }
        var names: [String: Name] = [:]
        var kept: [String: Kept] = [:]
        /// «+15 min» already in the timer of a block whose hours do not change, by step: the same order comes again after a cut, and nothing else would say so.
        var grown: [String: Date]?
        /// Sessions, by id, that began here because a client said it had started, and when they did. If it had ended by then, all of it is of more.
        var begun: [String: Date]?
        /// How much of a session's end that is, for the iPhone's «Deshacer».
        struct Lent: Codable, Equatable { var session: String, minutes: Int }
        var lent: Lent?
        /// The deletion that each step took back when it asked for a task that had been deleted, by step.
        struct Revived: Codable, Equatable { var deletion: String, at: Date }
        var revived: [String: Revived]?
        /// The last thing Ángel did on this Mac with each session, by id.
        var hand: [String: Date]?
        /// Blocks that left room by themselves for work past its time, by event: each place they had, until when, and where that left them.
        struct Aside: Codable, Equatable {
            struct Place: Codable, Equatable { var span: SyncSpan, until: Date }
            var places: [Place], now: SyncSpan, session: String
        }
        var aside: [String: Aside]?
        /// Tasks' changes that had not left yet when their order was given as done, by step.
        var owed: [String]?
        /// What he answered on the phone to the dates said before they come.
        var answers: [String: String]?
    }
    static let days = 14, far = 70
    /// Marks of what a client created, in the event's private url: they find it again if the app died right after.
    static let blockURL = "deepwork://block/"
    /// How long an order waits for Google's answer before it is given as done (Google's queue goes on, and a refusal
    /// is then said late, taking the rest of its order back).
    var patience: TimeInterval = 10
    /// How long a pass waits for Todoist, Notion or Reminders when they take a change and do not answer. Then it goes on with the blocks and the other
    /// orders: this one stays waiting, and it is looked at again as soon as they do.
    var listPatience: TimeInterval = 5
    static func slow(_ origin: TaskOrigin?) -> String { "\(origin.map { OrganizerText.source(origin: $0) } ?? "Una de tus listas") tarda en contestar" }
    /// The phone was slower than this to reach the Mac: the hours it says are recorded apart.
    static let slack: TimeInterval = 120

    private unowned let organizer: DesktopOrganizer
    private(set) var desk: SyncDesk!
    private var memory = Memory(), store: SyncFile, blocks: [SyncBlock]?, allDay: [CalendarEvent] = []
    private var far: (day: Date, read: Date, list: [CalendarEvent])?
    /// Tasks of the blocks that go to the clients as events: there they are in the list.
    private var withGuests: Set<String> = []
    private let local: [FolderSyncTransport]
    /// How many times it has looked at what waits, for the checks.
    private(set) var passes = 0
    private var pending = false, timer: Timer?, stopped = false
    /// Google's answers still to come, by order.
    @MainActor private final class Answer { var error: Error?, came = false, given = false }
    private var answers: [String: [Answer]] = [:], refusals: [String: (reason: String, back: Bool)] = [:]
    /// What a task made by an order could not keep, by order.
    private var lacking: [String: String] = [:]
    func lacks(_ order: String) -> String? { lacking.removeValue(forKey: order) }

    init(_ organizer: DesktopOrganizer, transports: [String: SyncTransport]) throws {
        self.organizer = organizer; local = transports.values.compactMap { $0 as? FolderSyncTransport }
        let folder = organizer.services.directory.appendingPathComponent("sync", isDirectory: true)
        store = SyncFile(folder.appendingPathComponent("blocks.json"))
        if let data = try store.load() { memory = try SyncCoding.decode(Memory.self, data) }
        desk = try SyncDesk(transports: transports, store: SyncFile(folder.appendingPathComponent("log.json")), host: self, now: organizer.now)
    }

    // MARK: When

    func start() {
        // Pushes are only a hint, so it also looks by itself.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.changed() } }
        timer?.tolerance = 15
        // An order of this Mac is seen at once.
        for folder in local { folder.watch { [weak self] in MainActor.assumeIsolated { self?.changed() } } }
        changed()
    }
    func stop() { stopped = true; timer?.invalidate(); timer = nil }
    /// After every render of the organizer, a push or a new local order. Several in a row are one pass.
    func changed() {
        if !landed.isEmpty { Task { [weak self, weak organizer] in if let self, let organizer, !stopped { await tellLanded(); withExtendedLifetime(organizer) {} } } }
        // Without a phone to answer there is still what waits here (Claude's orders).
        guard timer != nil || desk.inboxCount > 0, !pending, !stopped else { return }
        pending = true
        // Trying again what waits renders, and a render asks for a pass: with an origin down that is every few seconds, not without end.
        let pause: UInt64 = desk.inboxCount > 0 ? 5_000_000_000 : 500_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: pause)
            guard let self, !stopped else { return }
            pending = false; passes += 1
            await desk.sync()
            // Too soon after opening, and nothing says when it is not: it looks again by itself. For Google there is no need: what it says is drawn.
            if desk.inboxCount > 0, organizer.tasks.refreshedAt == nil, unready != nil { changed() }
        }
    }

    /// Of those owed, the ones whose origin has already answered.
    private var landed: [String] {
        guard let owed = memory.owed, !owed.isEmpty, unready == nil else { return [] }
        let going = Set(organizer.tasks.moving.map(\.id))
        return owed.filter { !going.contains($0) }
    }
    /// One that its origin refused in the end goes the way of a late refusal of Google. Not one that is as it was asked: done on the phone
    /// meanwhile, it is a conflict for the engine and nothing for Ángel.
    private func tellLanded() async {
        for id in landed {
            let order = String(id.prefix { $0 != "/" })
            if let unit = organizer.tasks.units.first(where: { $0.id == id }), [.failed, .expired, .conflict, .unconfirmed].contains(unit.status), !unit.writes.allSatisfy(Self.asAsked), desk.stands(order) {
                let source = unit.writes.first.flatMap { organizer.tasks.item(id: $0.taskID) }.map(OrganizerText.source) ?? "Su lista"
                // Only what the task was to keep, its priority or its length: the task is there.
                if id.hasSuffix("/detail") { organizer.shell?.notify("«\(unit.title)» está guardada, pero \(source) no guardó \(Self.lost(unit)).") }
                // Changed there meanwhile: what Ángel did stays, and so does the rest of the order.
                else if unit.status == .conflict { organizer.shell?.notify("«\(unit.title)» cambió en \(source): se queda como está allí.") }
                else { try? desk.refuse(order, reason: DesktopOrganizer.refusal(unit, source: source) ?? "\(source) no lo aceptó") }
            }
            memory.owed?.removeAll { $0 == id }; try? store.save(SyncCoding.encode(memory))
        }
        await desk.sync()
    }
    private static func lost(_ unit: TaskWriteUnit) -> String {
        unit.writes.filter { $0.state != .applied }.map { write -> String in if case .setPriority = write.change { return "su prioridad" }; return "su duración" }.joined(separator: " ni ")
    }
    static func asAsked(_ write: TaskWrite) -> Bool {
        switch write.state {
        case .applied: true
        case let .conflict(value): value == write.change.target
        case .failed("deleted"): write.change == .complete || write.change == .delete
        default: false
        }
    }

    // MARK: The photo

    private var now: Date { organizer.now() }
    private var calendar: Calendar { organizer.calendar }
    private var range: DateInterval {
        let start = calendar.startOfDay(for: now)
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: Self.days, to: start)!)
    }
    var unready: String? {
        // With the first reading stuck, the tasks of the last time are what there is. With none kept there would be an empty list.
        guard organizer.stateLoaded, organizer.tasks.refreshedAt != nil || !organizer.tasks.items.isEmpty && organizer.tasks.stuck(for: listPatience) else { return "Deep Work está arrancando en el Mac" }
        let status = organizer.runtime.calendar.events(in: CalendarRange(start: range.start, end: range.end)).status
        return blocks == nil && ["loading", "error"].contains(status) ? "El Mac está leyendo Google Calendar" : nil
    }

    func picture() -> SyncPicture {
        let now = now, range = range
        let status = organizer.runtime.calendar.events(in: CalendarRange(start: range.start, end: range.end)).status
        // Without an answer from Google the last blocks stay: an empty day would be a lie.
        if blocks == nil || !["loading", "error"].contains(status) {
            let reading = organizer.read(range)
            let day = drawn(reading, now: now); blocks = day.blocks; withGuests = day.withGuests; allDay = Self.allDay(reading, in: range)
        }
        let days = reminders(allDay)
        let blocks = blocks ?? [], items = organizer.tasks.items, ids = Set(items.map(\.id))
        let inBlocks = Set(blocks.flatMap { $0.tasks.map(\.id) }), context = organizer.columnContext(now: now)
        let open = organizer.workTasks.filter { !$0.completed && $0.repeats != TaskRepeat.yearly && !($0.parentID.map(ids.contains) ?? false) }
        let today = DateInterval(start: range.start, end: calendar.date(byAdding: .day, value: 1, to: range.start)!)
        let done = items.compactMap { item -> SyncDone? in
            guard item.completed, let at = organizer.state.tasksDone[item.id] ?? item.completedAt.flatMap(OriginTime.instant), today.contains(at) else { return nil }
            return SyncDone(id: item.id, title: item.title, project: project(item), at: at, due: Self.due(item.due), priority: item.priority)
        }
        var picture = SyncPicture(days: SyncSpan(start: range.start, end: range.end),
            tasks: open.map { task($0, in: context) }, blocks: blocks, work: work(),
            reminders: organizer.columnMemos(now).map(memo) + days, doneToday: done.sorted { ($0.at, $0.id) < ($1.at, $1.id) }, alerts: alerts(), further: further(now, besides: days), answers: memory.answers ?? [:], repeats: true, free: free)
        picture.reader = organizer.services.reader.map { SyncReader(url: $0.url, key: $0.key) }
        return picture
    }
    /// nil while no board of his has any.
    private var free: [SyncTask]? {
        let list = organizer.tasks.free
        guard !list.isEmpty else { return nil }
        return list.map { item in
            var one = task(item); one.backlog = item.labels.contains(TaskLabels.someday) ? true : nil
            one.about = organizer.aboutFree(item); one.page = item.url.isEmpty ? nil : item.url
            return one
        }.sorted { $0.id < $1.id }
    }
    func free(_ id: String) -> Bool { organizer.tasks.freeItem(id: id) != nil }
    /// The yearly dates and the days of the calendar of the next ten weeks that the phone does not get yet: papers are said eight before. From what this
    /// Mac keeps of the calendar, once an hour.
    private func further(_ now: Date, besides shown: [SyncReminder]) -> [SyncReminder] {
        let start = calendar.startOfDay(for: now)
        if far.map({ $0.day != start || now.timeIntervalSince($0.read) >= 3600 || now < $0.read }) ?? true {
            let from = calendar.date(byAdding: .day, value: Self.days, to: start)!, to = calendar.date(byAdding: .day, value: Self.far, to: start)!
            let own = organizer.runtime.calendar, query = own.events(in: CalendarRange(start: from, end: to))
            if query.status == "ready" {
                var reading = OrganizerReading(); reading.events = query.events; reading.kinds = Dictionary(query.events.map { ($0.eventID, own.workKind($0)) }, uniquingKeysWith: { a, _ in a })
                far = (start, now, Self.allDay(reading, in: DateInterval(start: from, end: to)))
            }
        }
        let memos = Set(organizer.columnMemos(now).map(\.id)), here = Set(shown.map(\.id)), plans = organizer.plans(now), own = Set(plans.map(\.eventID))
        // His plans as they are this minute, with what is inside; the rest, as they were that hour.
        let days = reminders((plans + (far?.list ?? []).filter { !own.contains($0.eventID) && !organizer.isPlan($0) }).sorted { ($0.start, $0.eventID) < ($1.start, $1.eventID) })
        return TaskMemo.upcoming(organizer.tasks.items.filter { $0.repeats == TaskRepeat.yearly && !memos.contains($0.id) }, today: start, calendar: calendar, yearly: Self.far).map(memo) + days.filter { !here.contains($0.id) }
    }
    /// The notices of blocks this Mac keeps for itself, by the ids clients know.
    private func alerts() -> [SyncAlert]? {
        guard let kept = organizer.notices?.duty.alerts, !kept.isEmpty else { return nil }
        return kept.compactMap { alert in organizer.todayEvents.first { $0.eventID == alert.block }.map { var said = alert; said.block = clientID($0); return said } }
    }

    private func project(_ item: TaskItem) -> String { organizer.catalog.project(item) ?? item.project }
    private static func due(_ due: TaskDue?) -> SyncDue? { due.map { SyncDue(day: $0.date, time: $0.time) } }
    private static func due(_ due: SyncDue?) -> TaskDue? { due.map { TaskDue(date: $0.day, time: $0.time) } }
    private static func origin(_ origin: TaskOrigin) -> String {
        switch origin {
        case .todoist: "todoist"
        case .notion: "notion"
        case .reminders: "reminders"
        }
    }
    private func task(_ item: TaskItem, in context: TaskColumnContext) -> SyncTask {
        var task = task(item)
        task.bucket = context.bucket(of: item, today: RoutineDays.key(now, calendar)).rawValue
        // Of the one under way it would change every minute, and each change is a photo.
        if task.bucket == TaskBucket.doing.rawValue, item.id != context.activeID, !context.running.contains(item.id) { task.worked = context.worked[item.id] }
        return task
    }
    private func task(_ item: TaskItem, later: Bool = false) -> SyncTask {
        SyncTask(id: item.id, title: item.title, project: project(item), due: Self.due(item.due), priority: item.priority, done: item.completed, later: later,
                 // A file is of this Mac: on the phone it opens nothing.
                 link: item.link.flatMap(TaskLink.clean).flatMap { $0.lowercased().hasPrefix("file:") ? nil : $0 },
                 repeats: item.repeats != nil && item.origin == .todoist ? true : nil,
                 origin: Self.origin(item.origin))
    }

    private func drawn(_ full: OrganizerReading, now: Date) -> (blocks: [SyncBlock], withGuests: Set<String>) {
        var reading = full
        // Old sessions say nothing about these days.
        reading.records = full.records.filter { record in
            record.endedAt == nil || PlannedEvents.event(record).flatMap { CalendarDates.parse($0.end) }.map { $0 > range.start } ?? false
                || record.endedAt.flatMap(CalendarDates.parse).map { $0 > range.start } ?? true
        }
        let events = Dictionary(reading.events.map { ($0.eventID, $0) }, uniquingKeysWith: { a, _ in a })
        let keys = Dictionary(reading.events.map { ($0.planKey, $0.eventID) }, uniquingKeysWith: { a, _ in a })
        var worked: [String: (seconds: Double, until: Date?)] = [:]
        for record in reading.records {
            guard let plan = PlannedEvents.event(record) else { continue }
            let id = keys[plan.planKey] ?? plan.eventID, own = Self.closed(record)
            worked[id, default: (0, nil)].seconds += own.seconds
            worked[id]!.until = [worked[id]!.until, own.until].compactMap { $0 }.max()
        }
        // A block with guests goes as an event: the iPhone, also one installed before this, neither moves nor pushes those.
        var withGuests: Set<String> = []
        let blocks = OrganizerPlan.items(reading, now: now).compactMap { item -> SyncBlock? in
            // Work with no block of the calendar: it is drawn, and stays where it was.
            guard let event = events[item.id] else {
                guard item.kind == .session, item.end > item.start, item.end <= now.addingTimeInterval(-1) else { return nil }
                return SyncBlock(id: item.id, title: item.title, span: SyncSpan(start: item.start, end: item.end), movable: false,
                                 worked: item.realMinutes * 60, workedUntil: item.end, finished: true)
            }
            let real = worked[item.id], own = item.kind == .block && (!item.guests || item.active || (real?.seconds ?? 0) > 0), linked = OrganizerPlan.taskID(url: event.url)
            let list = organizer.state.blockTasks[item.id].flatMap { $0.isEmpty ? nil : $0 } ?? linked.map { [BlockTask(taskID: $0, minutes: 0)] } ?? []
            if !own, item.guests { withGuests.formUnion(list.map(\.taskID)) }
            let entries = own ? list.compactMap { entry -> SyncBlockTask? in
                organizer.tasks.item(id: entry.taskID).map { SyncBlockTask(id: $0.id, title: $0.title, done: DesktopOrganizer.effectiveOutcome(entry, $0) == .complete) }
            } : []
            let name = linked.flatMap { organizer.tasks.item(id: $0) }.map(project) ?? ""
            // «Lo hice» leaves no session of its own: hours worked in a block already over close it too.
            let finished = own && !item.active && (item.finished || (item.end <= now && (real?.seconds ?? 0) > 0))
            var block = SyncBlock(id: clientID(event), title: DesktopOrganizer.blockName(event, organizer.tasks), project: name, span: SyncSpan(start: item.start, end: item.end),
                own: own, movable: own && (!item.guests || item.active) && event.ownedEditable, worked: Int(real?.seconds ?? 0), workedUntil: finished ? real?.until : nil, finished: finished, tasks: entries,
                meet: CalendarMeeting.link(event)?.absoluteString)
            block.stretches = item.stretches?.map { SyncStretch(session: $0.session, index: $0.index, start: $0.start, end: $0.end) }
            if let session = item.session, !item.pauses.isEmpty || block.stretches?.isEmpty == false {
                block.measuredStart = session.start
                block.pauses = item.pauses.map { pause in
                    let open = item.active && organizer.openSession?.phase == "paused" && pause.end == now
                    return SyncPause(start: pause.start, end: open ? nil : pause.end,
                                     name: organizer.state.pauseNames[DesktopOrganizer.pauseKey(item.id, pause.start)])
                }
            }
            return block
        }.sorted { ($0.span.start, $0.id) < ($1.span.start, $1.id) }
        return (blocks, withGuests)
    }
    /// Seconds in the stretches of a session that have ended, and when the last one did.
    private static func closed(_ record: SessionRecord) -> (seconds: Double, until: Date?) {
        guard let segments = record.segments, !segments.isEmpty else { return (record.elapsedMs / 1000, record.endedAt.flatMap(CalendarDates.parse)) }
        let ended = segments.filter { $0.removed != true && $0.end != nil }
        return (ended.reduce(0) { $0 + $1.elapsedMs / 1000 }, ended.compactMap { $0.end.flatMap(CalendarDates.parse) }.max())
    }

    func work() -> SyncWork? {
        guard let open = organizer.openSession else { return nil }
        let last = open.segments?.last, since = open.phase == "running" ? last.flatMap { $0.end == nil ? CalendarDates.parse($0.start) : nil } ?? open.since.map { Date(timeIntervalSince1970: $0 / 1000) } : nil
        // One of its own, with no block, that goes on past its time has no end any more: the iPhone would take it for over and speak while he works.
        let own = organizer.sessionBlock(open), target = open.mode == "timer" ? open.targetMs : own == nil ? nil : open.overtimeFromMs
        let block = own.map { id in memory.names[id]?.id ?? organizer.knownEvents.first { $0.eventID == id }.map(clientID) ?? id } ?? Self.sessionID(open)
        // Hours of the same block written down apart (worked on the iPhone with this Mac asleep) are of this session too.
        let before = PlannedEvents.event(open).map { plan in Int(worked(plan)) } ?? 0
        return SyncWork(block: block, title: open.objective, since: since, done: before + Int(Self.closed(open).seconds), target: target.map { before + Int($0 / 1000) })
    }

    private func memo(_ memo: TaskMemo) -> SyncReminder {
        let item = organizer.tasks.item(id: memo.id)
        return SyncReminder(id: memo.id, title: memo.title, due: SyncDue(day: memo.day, time: item?.due?.date == memo.day ? item?.due?.time : nil), yearly: item?.repeats == TaskRepeat.yearly)
    }
    /// Of those days and no others: the calendar may answer with more than was asked, and one of far would be told twice.
    private static func allDay(_ reading: OrganizerReading, in range: DateInterval) -> [CalendarEvent] {
        reading.events.filter { event in
            guard event.allDay, !event.cancelled, !event.declined, !event.isSegment, reading.kinds[event.eventID] != "hidden",
                  let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return false }
            return start < range.end && end > range.start
        }
    }
    private func reminders(_ events: [CalendarEvent]) -> [SyncReminder] {
        events.compactMap { event in
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
            let first = RoutineDays.key(start, calendar), last = RoutineDays.key(calendar.date(byAdding: .day, value: -1, to: end) ?? start, calendar)
            let inside = organizer.isPlan(event) ? organizer.checklist(event).compactMap { organizer.tasks.item(id: $0) }.map { SyncBlockTask(id: $0.id, title: $0.title, done: $0.completed) } : nil
            return SyncReminder(id: Self.dayID + clientID(event), title: event.title, due: SyncDue(day: first), yearly: event.recurrence.contains { $0.contains("FREQ=YEARLY") }, until: last > first ? last : nil, tasks: inside)
        }.sorted { ($0.due.day, $0.id) < ($1.due.day, $1.id) }
    }
    func plan(_ event: CalendarEvent) -> SyncReminder? { reminders([event]).first }
    /// How a day of the calendar is told from a reminder.
    private static let dayID = "event:"
    /// A session without a block still has a name to pause and end it by.
    private static func sessionID(_ record: SessionRecord) -> String { "session:" + record.id }

    // MARK: Looking things up

    /// The id clients know a block by: the one they gave it, or the calendar's.
    private func clientID(_ event: CalendarEvent) -> String { memory.names[event.eventID]?.id ?? Self.marked(event) ?? event.eventID }
    private static func marked(_ event: CalendarEvent) -> String? {
        if event.url.hasPrefix(blockURL) { return String(event.url.dropFirst(blockURL.count)) }
        // «deepwork://task/<task>/<block>»: a block made here carries eight letters; a client's, its whole id.
        guard event.url.hasPrefix(OrganizerPlan.taskURL) else { return nil }
        let parts = event.url.dropFirst(OrganizerPlan.taskURL.count).split(separator: "/")
        return parts.count == 2 && parts[1].count > 8 ? String(parts[1]) : nil
    }
    /// A day outside the photo as it is now. Google may need a moment to bring one never seen.
    func picture(of span: SyncSpan) -> SyncPicture {
        let day = DateInterval(start: span.start, end: span.end)
        var picture = SyncPicture(days: span, tasks: organizer.tasks.items.filter { !$0.completed }.map { task($0) }, work: work())
        picture.blocks = drawn(organizer.read(day), now: now).blocks.filter { $0.span.end > span.start && $0.span.start < span.end }
        return picture
    }
    func unready(for ops: [SyncOp]) -> String? {
        for op in ops {
            let span: SyncSpan, block: String?
            switch op {
            case let .createBlock(_, _, new, _): (span, block) = (new, nil)
            case let .changeBlock(id, from, _): (span, block) = (from, id)
            case let .editBlock(id, at, _, _): (span, block) = (SyncSpan(start: at, end: at), id)
            case let .removeBlock(id, _, old, _): (span, block) = (old, id)
            default: continue
            }
            let day = organizer.visibleRange(mode: .day, anchor: span.start)
            switch organizer.runtime.calendar.events(in: CalendarRange(start: day.start, end: day.end)).status {
            case "loading": return "El Mac está leyendo ese día de Google Calendar"
            case "error": return "Google Calendar no responde"
            default: break
            }
            // Before comparing its hours: with those of the session still in it, they would not be the ones the client saw.
            if let block, case let .later(why)? = held(block, span.start) { return why }
        }
        return nil
    }
    private func event(_ id: String, near day: Date? = nil) -> CalendarEvent? {
        func find(_ events: [CalendarEvent]) -> CalendarEvent? { events.first { !$0.allDay && ($0.eventID == id || clientID($0) == id) } }
        if let found = find(organizer.read(range).events) { return found }
        guard let day = day ?? memory.names.values.first(where: { $0.id == id })?.start ?? organizer.knownEvents.first(where: { clientID($0) == id }).flatMap({ CalendarDates.parse($0.start) }) else { return nil }
        return find(organizer.read(organizer.visibleRange(mode: .day, anchor: day)).events)
    }
    /// The block begun at `at`: last night's is not from today on, and one brought from far away is still there until it is moved.
    private func event(_ id: String, begun at: Date) -> CalendarEvent? { event(id, near: at) ?? event(id) }
    func moving(_ task: String) -> Bool {
        organizer.tasks.moving.contains { $0.writes.contains { $0.taskID == task && [.complete, .uncomplete].contains($0.change) } }
    }
    func stays(_ task: String) -> String? {
        // The last time asked for, though it was taken back before it left: a time before that one says nothing of it.
        let last = organizer.tasks.units.last { $0.writes.contains { $0.taskID == task && [.applied, .cancelled].contains($0.state) && [.complete, .uncomplete].contains($0.change) } }
        guard let went = organizer.tasks.wentOn(task), went.id == last?.id, let item = organizer.tasks.item(id: task) else { return nil }
        return "«\(item.title)» se repite y ya ha pasado a su siguiente fecha: cámbiala en \(OrganizerText.source(item))"
    }
    func task(_ id: String) -> SyncTask? { organizer.tasks.item(id: id).map { task($0, in: organizer.standing(now)) } }
    func block(_ id: String, near: Date?) -> SyncBlock? {
        guard let event = event(id, near: near), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
        let running = organizer.runningBlock?.eventID == event.eventID
        let own = OrganizerPlan.isBlock(event, kind: organizer.runtime.calendar.workKind(event)) && (!event.staysPut || running || worked(event) > 0)
        return SyncBlock(id: id, title: DesktopOrganizer.blockName(event, organizer.tasks), span: SyncSpan(start: start, end: end), own: own, movable: own && (!event.staysPut || running) && event.ownedEditable)
    }

    // MARK: Doing them

    func waits(_ step: String) -> Bool { organizer.tasks.moving.contains { $0.id == step } }
    func withdraw(_ step: String) async -> SyncResult? {
        if let late = taken.removeValue(forKey: step) { return late }
        // Asked for and not written anywhere yet, behind another change of its task: it cannot be taken back until it is.
        guard waits(step) else { return asking[step].map { .later($0) } }
        let why = asking[step] ?? Self.slow(organizer.tasks.origin(unit: step))
        guard let result = await soon(Self.undo + step, why, { [organizer, listPatience] in organizer.tasks.stuck(for: listPatience, unit: step) }, { await self.retract(step) }, late: { self.taken[step] = $0 }) else { return .later(why) }
        return result
    }
    private func retract(_ step: String) async -> SyncResult? {
        guard waits(step), let unit = await organizer.tasks.undo(unitID: step) else { return nil }
        defer { organizer.render() }
        guard unit.status == .undone || unit.status == .undoing else { return nil }
        for write in unit.writes {
            // It was only going to be done, or to exist.
            if write.change == .complete { organizer.state.tasksDone[write.taskID] = nil; organizer.saveState(); organizer.clearOutcome(write.taskID) }
            if case .create = write.change { leaveBlocks(write.taskID) }
        }
        return unit.status == .undone ? .done : .later("\(unit.writes.first.flatMap { organizer.tasks.item(id: $0.taskID) }.map(OrganizerText.source) ?? "El origen") no responde")
    }
    /// The iPhone's «Deshacer» is the opposite change, one more order: over one that has not left yet, that one goes no further.
    private func takeBack(_ op: SyncOp) async -> SyncResult? {
        let task: String, change: TaskChange
        switch op {
        case let .completeTask(id, done): (task, change) = (id, done ? .complete : .uncomplete)
        case let .setDue(id, _, to): (task, change) = (id, .setDue(Self.due(to)))
        case let .setTitle(id, _, to): (task, change) = (id, .setTitle(to))
        case let .setPriority(id, _, _, to): (task, change) = (id, .setPriority(to))
        case let .claimTask(id, _, _, taken): (task, change) = (id, taken ? .take : .leave(status: nil))
        case let .deleteTask(id, _, _): (task, change) = (id, .delete)
        case let .createTask(id, title, due, _): (task, change) = (id, .create(title: title, due: Self.due(due), origin: .todoist, parent: nil))
        default: return nil
        }
        guard let units = TaskSyncEngine.takenBack(by: change, of: task, in: organizer.tasks.units) else { return nil }
        for unit in units {
            guard let gone = await withdraw(unit) else { return nil }
            if gone != .done { return gone }
        }
        return .done
    }
    func perform(_ step: SyncStep) async -> SyncResult {
        // Blocks and sessions never wait for Todoist.
        guard let task = Self.task(step.op) else { return await make(step) }
        let origin = origin(step.op), why = Self.slow(origin)
        return await soon(step.id, why, { [organizer, listPatience] in organizer.tasks.stuck(for: listPatience, on: origin) }, {
            // What the Mac itself is sending now of that task counts as well.
            await self.organizer.tasks.landed(task)
            return await self.make(step)
        }) ?? .later(why)
    }
    /// The list a change is for: only that one holds it.
    private func origin(_ op: SyncOp) -> TaskOrigin? {
        if let task = Self.task(op), let item = organizer.tasks.known(id: task) { return item.origin }
        switch op {
        case .addReminder: return .reminders
        case let .createTask(_, _, _, detail): 
            guard let name = detail?.project.map(OrganizerDeadlines.folded) else { return organizer.services.createIn?.origin }
            return organizer.captureTargets().projects.first { OrganizerDeadlines.folded($0.name) == name }.flatMap { organizer.destination(id: $0.destination.id) }?.origin
        default: return nil
        }
    }
    private static func task(_ op: SyncOp) -> String? {
        switch op {
        case let .createTask(id, _, _, _), let .completeTask(id, _), let .setDue(id, _, _), let .setTitle(id, _, _), let .setPriority(id, _, _, _), let .claimTask(id, _, _, _), let .placeTask(id, _, _, _), let .deleteTask(id, _, _): id
        case let .addReminder(reminder), let .removeReminder(reminder): reminder.id
        default: nil
        }
    }
    private static let undo = "undo "
    /// What was asked of the lists and is still going on, by step, and what taking one back came to after its pass had gone on.
    private var asking: [String: String] = [:], taken: [String: SyncResult] = [:]
    func sending(_ order: String) -> String? {
        let own = order + "/"
        return asking.first { $0.key.hasPrefix(own) || $0.key.hasPrefix(Self.undo + own) }?.value
    }
    func has(_ step: String, detail: Bool) -> Bool {
        organizer.tasks.units.contains { $0.id == step && $0.status == .applied } && (!detail || organizer.tasks.units.contains { $0.id == step + "/detail" })
    }
    @MainActor private final class Race<T> {
        private var waiting: CheckedContinuation<T?, Never>?
        init(_ waiting: CheckedContinuation<T?, Never>) { self.waiting = waiting }
        var over: Bool { waiting == nil }
        /// False: the other one got there first.
        func end(_ value: T?) -> Bool { guard let waiting else { return false }; self.waiting = nil; waiting.resume(returning: value); return true }
    }
    /// `work`, or nil once an origin has it stuck. It goes on all the same, and when it ends the orders are looked at again: what it did is in the tasks'
    /// ledger, by the step's name, as when the app dies half-way.
    private func soon<T>(_ id: String, _ why: String, _ stuck: @escaping @MainActor () -> Bool, _ work: @escaping @MainActor () async -> T, late: @escaping @MainActor (T) -> Void = { _ in }) async -> T? {
        guard asking[id] == nil else { return nil }
        asking[id] = why
        return await withCheckedContinuation { waiting in
            let race = Race<T>(waiting)
            Task { [organizer] in
                let value = await work()
                asking[id] = nil
                if !race.end(value), !stopped {
                    late(value)
                    await desk.sync(); while desk.syncing { try? await Task.sleep(nanoseconds: 5_000_000) }
                    // Nobody came for it: whoever wanted it back has taken it out of its order.
                    if id.hasPrefix(Self.undo) { taken[String(id.dropFirst(Self.undo.count))] = nil }
                }
                withExtendedLifetime(organizer) {}
            }
            Task {
                while !race.over {
                    if stuck() { _ = race.end(nil) } else { try? await Task.sleep(nanoseconds: 50_000_000) }
                }
            }
        }
    }
    private func make(_ step: SyncStep) async -> SyncResult {
        if let undone = step.undoes, let withdrawn = await withdraw(undone) {
            if withdrawn == .done, case let .placeTask(id, _, _, to) = step.op, let bucket = TaskBucket(rawValue: to), let item = organizer.tasks.item(id: id) { _ = organizer.place(id, organizer.moving(item, to: bucket).kind) }
            return withdrawn
        }
        // Written down before it is done: its «Deshacer» deletes the task again.
        if case let .createTask(id, _, _, _) = step.op, let gone = deletion(id, step), gone.status == .applied || gone.status.isPending, memory.revived?[step.id] == nil {
            remember { $0.revived = ($0.revived ?? [:]).merging([step.id: .init(deletion: gone.id, at: now)]) { $1 } }
        }
        if let withdrawn = await takeBack(step.op) { return withdrawn }
        let result: SyncResult
        switch step.op {
        case let .createTask(id, title, due, detail):
            var place: String?, destination = organizer.services.createIn
            if let name = detail?.project {
                guard let project = organizer.captureTargets().projects.first(where: { OrganizerDeadlines.folded($0.name) == OrganizerDeadlines.folded(name) }) else { return .refused("No hay un proyecto «\(name)»") }
                destination = organizer.destination(id: project.destination.id) ?? destination; place = project.place
            }
            guard let destination else { return .refused("Conecta Todoist, Notion o Recordatorios en el Mac") }
            // Where it cannot come back it is made once, and its name says how often: refused, that would be lost.
            let rule = detail?.repeats.flatMap { TaskRule($0) }, keeps = organizer.source(destination.origin)?.repeats(destination.origin) == true
            var made = await create(id, title + (keeps ? "" : rule.map { " (\($0.spanish))" } ?? ""), due, destination, place, detail?.link.flatMap(TaskLink.clean), step.id, repeats: keeps ? rule?.text : nil)
            // The length goes last: a base with nowhere to keep it (Notion) stops there.
            let more = [detail?.priority.flatMap { (1...3).contains($0) ? TaskChange.setPriority($0) : nil }, detail?.minutes.map { TaskChange.setEstimate($0) }].compactMap { $0 }
            if made == .done, !more.isEmpty, organizer.tasks.item(id: id) != nil {
                // The task may still wait to go (seen here, not yet in its origin): this goes behind it, by itself, and the rest of
                // the order (its block) does not wait for it.
                let waits = organizer.tasks.units.contains { $0.id == step.id && $0.status.isPending }
                made = await confirm(step.id + "/detail", title, more.map { TaskWrite($0, taskID: id) }, destination.label, after: waits ? step.id : nil)
                switch made {
                case .later: if waits { made = .done }
                case .conflict, .refused:
                    // The task is there: it stays, with the rest of the order, and what it lacks is said.
                    lacking[step.order] = "\(destination.label) no ha guardado " + (organizer.tasks.units.first { $0.id == step.id + "/detail" }.map(Self.lost) ?? "todo")
                    made = .done
                case .done: break
                }
            }
            result = made
        case let .completeTask(id, done): result = await complete(id, done, step)
        case let .setDue(id, _, to):
            guard let item = organizer.tasks.item(id: id) else { return .refused("La tarea ya no existe") }
            // Taken back by what it wrote: if something else changed it since, that stays.
            if let undone = step.undoes, let unit = await organizer.tasks.undo(unitID: undone) {
                if unit.status == .undone { result = .done; break }
                if unit.status == .undoing { result = .later("\(OrganizerText.source(item)) no responde"); break }
            }
            // A day takes it out of «Esperando» and «Algún día», as on the Mac.
            let leaving = to == nil ? [] : [TaskLabels.waiting, TaskLabels.someday].filter(item.labels.contains).map { TaskWrite(.setLabel($0, add: false), taskID: id) }
            result = await confirm(step.id, item.title, leaving + [TaskWrite(.setDue(Self.due(to)), taskID: id)], OrganizerText.source(item))
            if Self.stands(result), let kind = organizer.placement(for: Self.due(to), of: id) { _ = organizer.place(id, kind) }
        case let .setTitle(id, _, to): result = await edit(id, .setTitle(to), step)
        case let .setPriority(id, _, _, to): result = await edit(id, .setPriority(to), step)
        case let .claimTask(id, title, _, taken): result = await claim(id, title, taken, step)
        case let .placeTask(id, _, _, to): result = await place(id, to, step)
        // Taking back an order that found the task already there: it was not that order's, it stays.
        case let .deleteTask(id, title, _):
            // Being brought back: until its list has said how it is, there is nothing to take away.
            if deletion(id, step)?.status == .undoing { result = .later("\(organizer.tasks.item(id: id).map(OrganizerText.source) ?? "La lista de «\(title)»") no responde"); break }
            // Undone, an order that found its task there takes nothing away; the one that brought it back from a deletion does.
            let revived = step.undoes.flatMap { memory.revived?[$0]?.deletion }.map { deletion in organizer.tasks.units.contains { $0.id == deletion && $0.status == .undone } } == true
            result = step.undoes == nil || revived || made(id, by: step) ? await delete(id, step) : .done
        case let .createBlock(id, title, span, tasks): result = create(id, title, span, tasks, step)
        case let .changeBlock(id, from, to): result = change(id, from, to, step)
        case let .editBlock(id, at, from, to): result = edit(id, at, from, to, step)
        case let .removeBlock(id, _, span, _): result = remove(id, span, step)
        case let .startWork(id, at): result = startWork(id, at, step)
        case let .pauseWork(id, title, since, at): result = stopWork(id, title, since, at, step, end: false)
        case let .finishWork(id, title, since, at): result = stopWork(id, title, since, at, step, end: true)
        case let .logWork(id, title, span): result = logWork(id, title, span, event(id, near: span.start), step)
        case .unlogWork:
            for record in organizer.runtime.sessions.records() where step.undoes.map({ record.id.hasPrefix($0 + "@") }) ?? logged(record, step.op) { _ = try? organizer.runtime.history.delete(id: record.id) }
            result = .done
        case let .addReminder(reminder): result = await keep(reminder, step)
        case let .removeReminder(reminder): result = await settle(reminder, step)
        case let .correctTime(id, from, start, end):
            guard let event = event(id, begun: from.start) else { return .refused("El bloque ya no está disponible") }
            result = organizer.correctTime(event.eventID, PlannerStretch(session: from.session, index: from.index, start: from.start, end: from.end), start, end)
        case let .describePause(id, start, from, name, register):
            guard let event = event(id, begun: start) else { return .refused("El bloque ya no está disponible") }
            result = organizer.describePause(event.eventID, start: start, from: from, title: name ?? "", register: register)
        case let .setPlan(from, to): result = plan(from, to, step)
        case let .note(key, value): remember { $0.answers = ($0.answers ?? [:]).merging([key: value]) { $1 } }; result = .done
        }
        // Drawn before answering: the photo that says «done» has it.
        organizer.render()
        return result
    }

    /// Hours written down by an order for that block and inside those: the iPhone's «Deshacer» of «Lo hice» says which, not by which order.
    private func logged(_ record: SessionRecord, _ op: SyncOp) -> Bool {
        guard case let .unlogWork(id, _, span) = op, let event = event(id, near: span.start), ordered(record, of: event), let start = CalendarDates.parse(record.startedAt), let end = record.endedAt.flatMap(CalendarDates.parse) else { return false }
        return start >= span.start.addingTimeInterval(-1) && end <= span.end.addingTimeInterval(1)
    }

    /// Written down by an order for that block, not measured here nor by hand.
    private func ordered(_ record: SessionRecord, of event: CalendarEvent) -> Bool {
        guard record.source == "manual", record.id.contains("/"), record.id.contains("@"), let plan = PlannedEvents.event(record) else { return false }
        return plan.planKey == event.planKey || plan.eventID == event.eventID
    }

    // MARK: Tasks

    private func create(_ id: String, _ title: String, _ due: SyncDue?, _ destination: OrganizerDestination, _ place: String?, _ link: String?, _ step: String, repeats: String? = nil) async -> SyncResult {
        guard organizer.tasks.item(id: id) == nil else { return .done }
        var write = TaskWrite(.create(title: title, due: Self.due(due), origin: destination.origin, parent: nil, place: place, link: link, repeats: repeats))
        // The client's id is the task's and the write's: sent twice, the origin and the ledger see one.
        write.taskID = id; write.operationID = id
        let units = organizer.tasks.units
        // Made already, and deleted since by him.
        if units.contains(where: { $0.id == step && $0.status == .applied }) { return .done }
        // An earlier one of it may have got there and is still being taken back: that one first, or there would be two.
        if units.contains(where: { unit in unit.id != step && unit.status == .undoing && unit.writes.contains { if case .create = $0.change { $0.taskID == id } else { false } } }) { return .later("\(destination.label) no responde") }
        // Deleted from here before: it comes back whole, with what the client never saw of it.
        let before = units.last { unit in unit.id != step && unit.writes.contains { $0.taskID == id && $0.change == .delete && $0.state == .applied && $0.undo != .undone } }
        if let before, let unit = await organizer.tasks.undo(unitID: before.id) {
            if unit.status == .undone { return .done }
            if unit.status == .undoing { return .later("\(destination.label) no responde") }
        }
        // That id is spent: the origin would only repeat what it answered then.
        if units.contains(where: { unit in unit.id != step && unit.writes.contains { $0.operationID == id } }) { write.operationID = step }
        return await confirm(step, title, [write], destination.label)
    }
    /// The same write goes through the task engine once, whatever times it is asked: the ledger knows it by `id`.
    private func confirm(_ id: String, _ title: String, _ writes: [TaskWrite], _ source: String, after: String? = nil) async -> SyncResult {
        let stored = await organizer.tasks.confirm(TaskWriteUnit(id: id, title: title, writes: writes, dependsOn: after.map { [$0] } ?? []))
        guard let stored else { return .later("\(source) no responde") }
        return Self.result(stored, source)
    }
    private static func result(_ stored: TaskWriteUnit, _ source: String) -> SyncResult {
        switch stored.status {
        case .applied: return .done
        case .pending, .partial, .waiting: return .later("\(source) no responde")
        // It may be there: it is looked for in a few minutes, never sent twice.
        case .uncertain: return .later("\(source) no ha dicho si lo tiene; se comprueba en unos minutos")
        case .conflict: return .conflict("La tarea cambió en \(source)")
        case .expired: return .refused("Esa hora ya había pasado")
        default: return .refused(DesktopOrganizer.refusal(stored, source: source) ?? "\(source) no aceptó el cambio")
        }
    }
    private func edit(_ id: String, _ change: TaskChange, _ step: SyncStep) async -> SyncResult {
        guard let item = organizer.tasks.item(id: id) else { return .refused("La tarea ya no existe") }
        return await confirm(step.id, item.title, [TaskWrite(change, taskID: id)], OrganizerText.source(item))
    }
    private static func stands(_ result: SyncResult) -> Bool { switch result { case .done, .later: true; case .conflict, .refused: false } }
    private func place(_ id: String, _ to: String, _ step: SyncStep) async -> SyncResult {
        guard let item = organizer.tasks.item(id: id) else { return .refused("La tarea ya no existe") }
        guard let bucket = TaskBucket(rawValue: to) else { return .refused("Actualiza Deep Work en el Mac") }
        let (changes, kind) = organizer.moving(item, to: bucket)
        let result: SyncResult = changes.isEmpty ? .done : await confirm(step.id, item.title, changes.map { TaskWrite($0, taskID: id) }, OrganizerText.source(item))
        // Kept here at once, also while its list does not answer.
        if Self.stands(result) { _ = organizer.place(id, kind) }
        return result
    }
    /// Taken from the phone: its board is asked first whether it is still nobody's. Given back, what it had there comes back with it.
    private func claim(_ id: String, _ title: String, _ taken: Bool, _ step: SyncStep) async -> SyncResult {
        guard let item = organizer.tasks.known(id: id) else { return taken ? .conflict("Ya la tiene otra persona") : .done }
        let source = OrganizerText.source(item)
        if taken {
            let stored = await organizer.tasks.confirm(TaskWriteUnit(id: step.id, title: title, writes: [TaskWrite(.take, taskID: id)]))
            guard let stored else { return .later("\(source) no responde") }
            if stored.writes.allSatisfy(Self.asAsked) { return .done }
            return stored.status == .conflict ? .conflict("Ya la tiene otra persona") : Self.result(stored, source)
        }
        leaveBlocks(id)
        // By what took it: only that knows the state it had.
        if let made = organizer.tasks.units.last(where: { unit in unit.writes.contains { $0.taskID == id && $0.change == .take && $0.state == .applied && $0.undo != .undone } }),
           let unit = await organizer.tasks.undo(unitID: made.id) {
            switch unit.status {
            case .undone: return .done
            case .undoing: return .later("\(source) no responde")
            default: return .conflict("La tarea cambió en \(source)")
            }
        }
        return await confirm(step.id, title, [TaskWrite(.leave(status: nil), taskID: id)], source)
    }
    private func complete(_ id: String, _ done: Bool, _ step: SyncStep) async -> SyncResult {
        guard let item = organizer.tasks.item(id: id) else { return done ? .done : .refused("La tarea ya no existe") }
        let source = OrganizerText.source(item), change: TaskChange = done ? .complete : .uncomplete
        // One that repeats is open again once done: only the write itself knows that this order already did it.
        if let unit = organizer.tasks.units.first(where: { $0.id == step.id }) { return unit.status == .undone ? .done : Self.result(unit, source) }
        // Asked for before and still on its way: the engine sends it by itself.
        func queued() -> Bool { organizer.tasks.units.contains { $0.status.isPending && $0.writes.contains { $0.taskID == id && $0.change == change } } }
        if queued() { return .later("\(source) no responde") }
        // As asked only on the face of it: the opposite is on its way, so this goes behind it.
        guard item.completed != done else { return moving(id) ? await confirm(step.id, item.title, [TaskWrite(change, taskID: id)], source) : .done }
        let refusal = await withCheckedContinuation { (answer: CheckedContinuation<String?, Never>) in
            organizer.complete(id, unit: step.id, settled: { reason, _ in answer.resume(returning: reason) }, offer: false)
        }
        if queued() { return .later("\(source) no responde") }
        if organizer.tasks.item(id: id)?.completed ?? done == done { return .done }
        return refusal.map(SyncResult.refused) ?? .done
    }
    /// The last time that task was deleted from here, other than by this step.
    private func deletion(_ id: String, _ step: SyncStep) -> TaskWriteUnit? {
        organizer.tasks.units.last { unit in unit.id != step.id && unit.writes.contains { $0.taskID == id && $0.change == .delete } }
    }
    /// Whether the order this step undoes is the one that wrote the task down.
    private func made(_ id: String, by step: SyncStep) -> Bool {
        organizer.tasks.units.contains { unit in unit.id == step.undoes && unit.writes.contains { if case .create = $0.change { $0.taskID == id } else { false } } }
    }
    private func leaveBlocks(_ id: String) {
        for block in organizer.state.blockTasks.keys { organizer.state.blockTasks[block]?.removeAll { $0.taskID == id } }
        organizer.state.blockTasks = organizer.state.blockTasks.filter { !$0.value.isEmpty }; organizer.saveState()
    }
    /// The undo of a creation. In the origin it is a discard; edited since, the usual delete.
    private func delete(_ id: String, _ step: SyncStep) async -> SyncResult {
        let title = organizer.tasks.item(id: id)?.title ?? "", source = organizer.tasks.item(id: id).map(OrganizerText.source) ?? ""
        leaveBlocks(id)
        if let undone = step.undoes, let unit = await organizer.tasks.undo(unitID: undone) {
            if unit.status == .undone || organizer.tasks.item(id: id) == nil { return .done }
            if unit.status == .undoing { return .later("\(source) no responde") }
        }
        return await confirm(step.id, title, [TaskWrite(.delete, taskID: id)], source)
    }

    // MARK: Blocks

    /// Starts a write and leaves its answer for `finish`; `write` returns false when it already wrote.
    private func google(_ step: SyncStep, _ write: (@escaping (Error?) -> Void) throws -> Bool) -> SyncResult {
        let answer = Answer(), order = step.order
        do {
            let queued = try write({ [weak self] error in
                answer.error = error; answer.came = true
                guard let self, answer.given else { return }
                if let error { refusals[order] = (refusals[order]?.reason ?? Self.words(error), refusals[order]?.back ?? true && step.id.hasSuffix("/back")) }
                // Taken back only once Google has said everything: a change still on its way could land on top.
                guard !onItsWay(order) else { return }
                answers[order] = nil
                guard let refusal = refusals.removeValue(forKey: order) else { return }
                try? desk.refuse(order, reason: refusal.reason, back: refusal.back)
                // This pass outlives the answer: what it looks at stays until it ends.
                Task { [organizer] in await self.desk.sync(); withExtendedLifetime(organizer) {} }
            })
            if !queued { answer.came = true }
        } catch { return .refused(Self.words(error)) }
        answers[order, default: []].append(answer)
        // The calendar keeps one undo, now of this change: ⌘Z on the Mac must not take back what was done elsewhere.
        organizer.liveUndo = nil; organizer.shell?.forgetUndo()
        return .done
    }
    /// Google answers a whole order at once: every write is already on its way.
    func finish(_ order: String) async -> SyncResult {
        let list = answers[order] ?? [], limit = Date().addingTimeInterval(patience)
        while list.contains(where: { !$0.came }), Date() < limit { try? await Task.sleep(nanoseconds: 10_000_000) }
        answers[order] = list.filter { !$0.came }
        if answers[order]!.isEmpty { answers[order] = nil }
        if let error = list.lazy.compactMap(\.error).first { return .refused(Self.words(error)) }
        list.forEach { $0.given = true }
        let steps = organizer.tasks.moving.filter { $0.status.isPending && $0.id.hasPrefix(order + "/") && !$0.id.hasSuffix("/back") }.map(\.id)
        let new = steps.filter { memory.owed?.contains($0) != true }
        if !new.isEmpty { memory.owed = (memory.owed ?? []) + new; try? store.save(SyncCoding.encode(memory)) }
        return .done
    }
    /// Something of it is only on this Mac: its origin has not taken it yet.
    func onItsWay(task id: String) -> Bool { organizer.tasks.moving.contains { $0.writes.contains { $0.taskID == id } } }
    /// Anything of it, asked for a while ago: it waits, or part of it has not got to its place.
    func going(_ order: String) -> Bool { desk.asked(order) != nil || onItsWay(order) || organizer.tasks.moving.contains { $0.id.hasPrefix(order + "/") } }
    /// Given as done, and Google has not said so yet.
    func onItsWay(_ order: String) -> Bool { answers[order]?.contains { !$0.came } ?? false }
    private static func words(_ error: Error) -> String { error.localizedDescription }
    /// nil: blocks can be written.
    private var calendarOff: SyncResult? {
        switch organizer.runtime.calendar.events(in: CalendarRange(start: range.start, end: range.end)).status {
        case "ready", "signin": organizer.runtime.calendar.settings.destination.isEmpty ? .refused("Elige un calendario en los Ajustes del Mac") : nil
        case "off": .refused("Conecta Google Calendar en el Mac")
        default: .later("Google Calendar no responde")
        }
    }
    private func remember(_ edit: (inout Memory) -> Void) {
        edit(&memory)
        let old = now.addingTimeInterval(-60 * 86400)
        memory.names = memory.names.filter { $0.value.start > old }; memory.kept = memory.kept.filter { $0.value.at > now.addingTimeInterval(-7 * 86400) }
        memory.grown = memory.grown?.filter { $0.value > now.addingTimeInterval(-7 * 86400) }
        memory.begun = memory.begun?.filter { $0.value > now.addingTimeInterval(-7 * 86400) }
        memory.revived = memory.revived?.filter { $0.value.at > now.addingTimeInterval(-7 * 86400) }
        memory.hand = memory.hand?.filter { $0.value > now.addingTimeInterval(-7 * 86400) }
        memory.aside = memory.aside?.filter { $0.value.places.last.map { $0.until > now.addingTimeInterval(-7 * 86400) } ?? false }
        // Lost, the marks in the events still name them.
        try? store.save(SyncCoding.encode(memory))
    }

    private func create(_ id: String, _ title: String, _ span: SyncSpan, _ list: [SyncBlockTask], _ step: SyncStep) -> SyncResult {
        // Google refused to take that very block away: it is there, seen from here or not, and there would be two.
        if let undone = step.undoes, organizer.state.held[undone]?.refused == true { return .done }
        if let off = calendarOff { return off }
        // The app died after creating it and before writing it down.
        if let made = event(id, near: span.start) { remember { $0.names[made.eventID] = .init(id: id, start: span.start) }; return .done }
        let kept = memory.kept[id], runtime = organizer.runtime
        var fields = kept?.event ?? CalendarEvent(calendarID: runtime.calendar.settings.destination, title: title, start: "", end: "")
        fields.eventID = ""; fields.externalID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false; fields.recurrence = []
        fields.start = CalendarDates.text(span.start); fields.end = CalendarDates.text(span.end)
        fields.url = list.first.map { OrganizerPlan.taskURL + $0.id + "/" + id } ?? Self.blockURL + id
        let kind = kept.map { runtime.calendar.workKind($0.event) }.flatMap { ["deep", "shallow"].contains($0) ? $0 : nil } ?? "deep"
        var made: String?
        func note(_ event: CalendarEvent) {
            made = event.eventID
            remember { $0.names[event.eventID] = .init(id: id, start: span.start); $0.kept[id] = nil }
            organizer.keepShown(event)
            if !list.isEmpty {
                organizer.state.blockTasks[event.eventID] = list.map { entry in kept?.tasks?.first { $0.taskID == entry.id } ?? BlockTask(taskID: entry.id, minutes: 0) }
                organizer.noteBlockDay(event.eventID, start: span.start); organizer.saveState()
            }
            organizer.render()
        }
        return google(step) { answered in
            let write = { try runtime.calendar.createInBackground(fields, kind: kind, done: { [weak self] error in
                if error != nil, let made { self?.drop(made) }
                answered(error); self?.organizer.render()
            }) }
            guard let shown = try CalendarAsker.$step.withValue(step.id, operation: { try CalendarAsker.$instead.withValue(kept?.event.eventID, operation: write) }) else { note(try runtime.calendar.create(fields, kind: kind)); return false }
            note(shown); return true
        }
    }
    /// Google refused it: nothing of it stays.
    private func drop(_ eventID: String) {
        organizer.googleCache.removeAll { $0.eventID == eventID }
        organizer.state.blockTasks[eventID] = nil; organizer.state.blockDays[eventID] = nil; organizer.saveState()
        remember { $0.names[eventID] = nil }
    }

    func sameDay(_ one: Date, _ other: Date) -> Bool { calendar.isDate(one, inSameDayAs: other) }
    private func lent(_ session: SessionRecord) -> Int { memory.lent?.session == session.id ? memory.lent!.minutes : 0 }
    func keeps(_ id: String) -> Bool { organizer.runningBlock.map { $0.staysPut && (clientID($0) == id || $0.eventID == id) } == true }
    func lent(_ id: String, from: SyncSpan, to: SyncSpan) -> Bool {
        guard to.start == from.start, to.end < from.end, let open = organizer.openSession, let event = organizer.runningBlock, clientID(event) == id || event.eventID == id else { return false }
        return lent(open) >= Int(from.end.timeIntervalSince(to.end) / 60)
    }
    /// Its session's hours, just taken away here («Lo hice», undone), may be still in the event: until it is as it was nothing else can be written in it.
    private func held(_ id: String, _ near: Date) -> SyncResult? {
        guard event(id, near: near)?.isSegment == true else { return nil }
        // What this same pass owes the calendar goes first.
        organizer.runtime.settleNow()
        guard let event = event(id, near: near), event.isSegment, organizer.runtime.calendar.releasing(event.eventID) else { return nil }
        return .later("Google aún tiene las horas que se han quitado de ese bloque")
    }
    private static func span(_ event: CalendarEvent) -> SyncSpan? {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
        return SyncSpan(start: start, end: end)
    }
    var asides: [String: Memory.Aside] { memory.aside ?? [:] }
    /// Nobody asked for these: work past its time went over them (`followOvertime`). `after`: what was known before moving them.
    func setAside(_ moves: [(event: CalendarEvent, to: SyncSpan)], for session: String, after known: [String: Memory.Aside]) {
        remember { memory in
            for (event, to) in moves {
                guard let from = Self.span(event) else { continue }
                let before = known[event.eventID].flatMap { Self.stands($0, from) ? $0.places : nil } ?? []
                memory.aside = (memory.aside ?? [:]).merging([event.eventID: .init(places: before + [.init(span: from, until: now)], now: to, session: session)]) { $1 }
            }
        }
    }
    /// Somebody has chosen where they go: that is theirs.
    func forgetAside(_ events: [String]) {
        guard events.contains(where: { memory.aside?[$0] != nil }) else { return }
        remember { memory in events.forEach { memory.aside?[$0] = nil } }
    }
    /// Where it was left, or where it was before a last push that Google refused.
    private static func stands(_ aside: Memory.Aside, _ span: SyncSpan) -> Bool { span == aside.now || span == aside.places.last?.span }
    /// Nobody works in it, nor has: its hours are only a plan.
    private func idle(_ event: CalendarEvent) -> Bool { organizer.openSession.flatMap(organizer.sessionBlock) != event.eventID && worked(event) == 0 }
    func aside(_ id: String, from span: SyncSpan) -> Bool {
        guard let event = event(id, near: span.start), let aside = memory.aside?[event.eventID], let there = Self.span(event), Self.stands(aside, there), idle(event) else { return false }
        return aside.places.contains { $0.span == span }
    }
    /// That work had ended at `until`, and this Mac did not know: what left it room afterwards goes back to where it was then. All of it or nothing: one
    /// that somebody has moved, begun or worked since stays, and if by now there is something else in the place of any, they all stay.
    @discardableResult private func comeBack(_ session: SessionRecord, _ until: Date, ended: Bool) -> Bool {
        let own = organizer.sessionBlock(session)
        let back = asides.compactMap { id, aside -> (event: CalendarEvent, from: SyncSpan, to: SyncSpan)? in
            guard aside.session == session.id, let place = aside.places.first(where: { $0.until > until })?.span, let event = event(id, near: aside.now.start), let there = Self.span(event),
                  Self.stands(aside, there), place != there, !event.staysPut, idle(event) else { return nil }
            return (event, there, place)
        }.sorted { $0.to.start < $1.to.start }
        guard !back.isEmpty else { return false }
        let ids = Set(back.map(\.event.eventID) + [own].compactMap { $0 }), days = Set(back.map { calendar.startOfDay(for: $0.to.start) })
        // A session's own stretches take no room: they are what was worked, not what was planned.
        let others = days.flatMap { organizer.read(organizer.visibleRange(mode: .day, anchor: $0)).events }.filter { !$0.allDay && !$0.isSegment && !$0.cancelled && !$0.declined && !ids.contains($0.eventID) }.compactMap(Self.span)
        guard !back.contains(where: { move in others.contains { $0.start < move.to.end && $0.end > move.to.start } }) else { return false }
        let runtime = organizer.runtime, clock = DateFormatter(); clock.calendar = calendar; clock.timeZone = calendar.timeZone; clock.dateFormat = "H:mm"
        var done: [(title: String, at: Date)] = []
        for (event, there, place) in back {
            let id = event.eventID
            var fields = event; fields.start = CalendarDates.text(place.start); fields.end = CalendarDates.text(place.end)
            let answered: (Error?) -> Void = { [weak self, organizer] error in
                if error != nil {
                    // It stays where Google has it, and what is asked over the hours it had is still taken.
                    self?.remember { $0.aside?[id]?.now = there }
                    organizer.shell?.notify("«\(event.title)» no ha vuelto a las \(clock.string(from: place.start)): Google no lo ha cambiado."); organizer.render()
                }
            }
            do { if try !runtime.calendar.updateInBackground(event, to: fields, done: answered) { try runtime.calendar.update(event, to: fields, scope: .this) } } catch { organizer.shell?.notify("«\(event.title)» no ha vuelto a las \(clock.string(from: place.start)): \(error.localizedDescription)"); continue }
            done.append((event.title, place.start))
            remember {
                $0.aside?[id]?.places.append(.init(span: there, until: now)); $0.aside?[id]?.now = place
                $0.names[id]?.start = place.start
            }
        }
        guard let first = done.first else { return false }
        let name = session.objective.isEmpty ? "Deep work" : session.objective, what = done.count == 1 ? "«\(first.title)» vuelve a las \(clock.string(from: first.at))" : "\(done.count) bloques vuelven a su hora"
        organizer.shell?.notify("«\(name)» \(ended ? "terminó" : "se paró") a las \(clock.string(from: until)) en el iPhone: \(what).", expiresAfter: 8)
        return true
    }
    /// The timer is the block's again: nothing of it is lent.
    func settled() { if memory.lent != nil { remember { $0.lent = nil } } }
    private func change(_ id: String, _ from: SyncSpan, _ to: SyncSpan, _ step: SyncStep) -> SyncResult {
        if let wait = held(id, from.start) { return wait }
        guard let event = event(id, near: from.start) else { return .refused("El bloque ya no existe") }
        let reading = organizer.read(organizer.visibleRange(mode: .day, anchor: from.start)), runtime = organizer.runtime
        // Only the timer follows, and only for the iPhone: a thread is told hours, and these stay as they are.
        let open = step.ours || to.start != from.start || organizer.runningBlock?.eventID != event.eventID ? nil : organizer.openSession
        // What comes is how much longer: «+15 min» twice are thirty.
        let more = Int(to.end.timeIntervalSince(from.end) / 60)
        func lend(_ open: SessionRecord) -> SyncResult {
            do {
                if more > 0 { try runtime.commands.addTime(minutes: more) }
                else { try runtime.commands.retarget(endAtMs: (now.timeIntervalSince1970 + organizer.secondsLeft(open) + Double(more * 60)) * 1000, objective: nil) }
            } catch { return .refused(Self.words(error)) }
            let had = lent(open)
            remember { $0.grown = ($0.grown ?? [:]).merging([step.id: now]) { $1 }; $0.lent = .init(session: open.id, minutes: had + more) }
            organizer.scheduleEndWarning(); return .done
        }
        if open != nil, memory.grown?[step.id] != nil { return .done }
        // What was lent to the timer alone goes back from it alone, also with nobody in the block by now. Never because of a pause next to a meeting.
        if let open, more < 0, !step.resumes, !step.pauses, lent(open) >= -more { return lend(open) }
        if event.staysPut {
            let refusal = SyncResult.refused("Tiene \(event.hasOtherAttendees ? "invitados" : "una sala reservada"): cámbialo en el Mac")
            guard let open else { return refusal }
            // «Seguir» next to a meeting, or a pause after several with no network, asks for a shorter end: there is nothing to take from the timer.
            if more == 0 || more < 0 && (step.resumes || step.pauses) { return .done }
            // Any other shorter hour was the event's, before it had to stay.
            guard more > 0, step.undoes.map({ memory.grown?[$0] != nil }) ?? true else { return refusal }
            return lend(open)
        }
        guard !reading.stale else { return .later("Google pide volver a entrar en el Mac") }
        var fields = event; fields.start = CalendarDates.text(to.start); fields.end = CalendarDates.text(to.end)
        let day = organizer.state.blockDays[event.eventID]
        func noted(_ new: String?) { organizer.state.blockDays[event.eventID] = new; organizer.saveState() }
        // Where the Mac had left it by itself, it is the same hour, now asked for.
        forgetAside([event.eventID])
        if Self.span(event) == to { return .done }
        // Google holds what was worked: only the plan its session keeps moves, as in the window.
        if reading.worked[event.eventID] != nil { return organizer.replanSessions(from: event, to: fields) == nil ? .refused("Este bloque no se puede mover") : .done }
        var replanned: (() -> Void)?
        return google(step) { answered in
            let queued = try CalendarAsker.$step.withValue(step.id) { try runtime.calendar.updateInBackground(event, to: fields, done: { error in
                if error != nil { replanned?(); noted(day) }
                answered(error)
            }) }
            if !queued { try runtime.calendar.update(event, to: fields, scope: .this) }
            replanned = organizer.replanSessions(from: event, to: fields)
            remember { $0.names[event.eventID]?.start = to.start }
            if day != nil { noted(RoutineDays.key(to.start, calendar)) }
            organizer.render()
            return queued
        }
    }

    /// Its name goes to Google; its tasks are kept here, and in the event's url while it has only one.
    private func edit(_ id: String, _ at: Date, _ from: SyncBlockText, _ to: SyncBlockText, _ step: SyncStep) -> SyncResult {
        if let wait = held(id, at) { return wait }
        guard let event = event(id, near: at) else { return .refused("El bloque ya no existe") }
        let reading = organizer.read(organizer.visibleRange(mode: .day, anchor: at)), runtime = organizer.runtime, key = event.eventID
        let worked = reading.worked[key] != nil, linked = OrganizerPlan.taskID(url: event.url), old = organizer.state.blockTasks[key], day = organizer.state.blockDays[key]
        let now = old.flatMap { $0.isEmpty ? nil : $0 } ?? linked.map { [BlockTask(taskID: $0, minutes: 0)] } ?? []
        let list = to.merged(into: now.map { SyncBlockTask(id: $0.taskID, title: "") }, from: from).map { entry in now.first { $0.taskID == entry.id } ?? BlockTask(taskID: entry.id, minutes: 0) }
        var fields = event
        if event.hasOtherAttendees, from.title != to.title { return .refused("Tiene invitados: cámbiale el nombre en el Mac") }
        if from.title != to.title { fields.title = to.title }
        if !event.hasOtherAttendees, let linked, !list.contains(where: { $0.taskID == linked }), !worked || list.isEmpty { fields.url = list.first.map { OrganizerPlan.taskURL + $0.taskID + "/" + id } ?? Self.blockURL + id }
        func keep(_ tasks: [BlockTask]?, _ day: String?) {
            organizer.state.blockTasks[key] = tasks; organizer.state.blockDays[key] = day; organizer.saveState()
        }
        func note() {
            keep(list.isEmpty ? nil : list, day)
            organizer.leaveFocus(of: Set(now.map(\.taskID)).subtracting(list.map(\.taskID)), in: key)
            if !list.isEmpty { organizer.noteBlockDay(key, start: at); organizer.saveState() }
            organizer.render()
        }
        guard fields != event else { note(); return .done }
        guard !worked else { return .refused("Ya guarda tiempo trabajado: su nombre se cambia en el Historial del Mac") }
        guard !reading.stale else { return .later("Google pide volver a entrar en el Mac") }
        organizer.hold(step.id, key, after: list.isEmpty ? nil : list)
        return google(step) { answered in
            let queued = try CalendarAsker.$step.withValue(step.id) { try runtime.calendar.updateInBackground(event, to: fields, done: { [organizer] error in
                if error != nil { organizer.putListBack(step.id) }
                answered(error)
            }) }
            if !queued { try runtime.calendar.update(event, to: fields, scope: .this) }
            note()
            return queued
        }
    }

    private func remove(_ id: String, _ span: SyncSpan, _ step: SyncStep) -> SyncResult {
        if let wait = held(id, span.start) { return wait }
        guard let event = event(id, near: span.start) else { return .done }
        guard !event.staysPut else { return .refused("Tiene \(event.hasOtherAttendees ? "invitados" : "una sala reservada"): bórralo en el Mac") }
        let reading = organizer.read(organizer.visibleRange(mode: .day, anchor: span.start)), runtime = organizer.runtime
        guard !reading.stale else { return .later("Google pide volver a entrar en el Mac") }
        guard reading.worked[event.eventID] == nil else { return .refused("Ya guarda tiempo trabajado: quítalo desde el Historial del Mac") }
        remember { $0.kept[id] = .init(event: event, tasks: organizer.state.blockTasks[event.eventID], at: now) }
        organizer.hold(step.id, event.eventID, after: nil)
        let result = google(step) { answered in
            let queued = try CalendarAsker.$step.withValue(step.id) { try runtime.calendar.removeInBackground(event, done: { [organizer] error in
                if error != nil { organizer.putListBack(step.id) }
                answered(error)
            }) }
            if !queued { try runtime.calendar.remove(event, scope: .this) }
            organizer.googleCache.removeAll { $0.eventID == event.eventID }
            organizer.state.blockTasks[event.eventID] = nil; organizer.state.blockDays[event.eventID] = nil; organizer.saveState()
            organizer.render()
            return queued
        }
        // Its session ends with it, its time kept, as in the window.
        if result == .done, let open = organizer.openSession, organizer.sessionBlock(open) == event.eventID { try? runtime.commands.finish() }
        return result
    }

    // MARK: Plans

    private func planEvent(_ id: String, _ days: SyncReminder) -> CalendarEvent? {
        let raw = String(id.dropFirst(Self.dayID.count)), known = organizer.plans(now)
        func own(_ event: CalendarEvent) -> Bool { event.eventID == raw || clientID(event) == raw }
        if let found = known.first(where: own) { return found }
        guard let day = RoutineDays.date(days.due.day, calendar) else { return nil }
        return organizer.read(organizer.visibleRange(mode: .day, anchor: day)).events.first { organizer.isPlan($0) && own($0) }
    }
    /// Made, changed or taken away: its name and its days are Google's, what is inside is kept here.
    private func plan(_ from: SyncReminder?, _ to: SyncReminder?, _ step: SyncStep) -> SyncResult {
        guard let id = (to ?? from)?.id, id.hasPrefix(Self.dayID) else { return .refused("Actualiza Deep Work en el iPhone") }
        if let off = calendarOff { return off }
        let runtime = organizer.runtime, raw = String(id.dropFirst(Self.dayID.count)), there = planEvent(id, (from ?? to)!)
        func keep(_ tasks: [SyncBlockTask], in event: CalendarEvent) {
            let ids = Set(tasks.map(\.id)), old = organizer.state.blockTasks[event.eventID] ?? []
            // In one place only.
            for other in organizer.plans(now) where other.eventID != event.eventID { for id in ids { organizer.leavePlan(id, other.eventID) } }
            let list = tasks.map { entry in old.first { $0.taskID == entry.id } ?? BlockTask(taskID: entry.id, minutes: 0) }
            for entry in list where !old.contains(entry) && organizer.state.placed[entry.taskID]?.kind != .doing { organizer.state.placed[entry.taskID] = nil }
            organizer.state.blockTasks[event.eventID] = list.isEmpty ? nil : list
            if list.isEmpty { organizer.state.blockDays[event.eventID] = nil } else { organizer.noteBlockDay(event.eventID, start: CalendarDates.parse(event.start)) }
            organizer.saveState(); organizer.forgetPlans()
        }
        guard let to else {
            guard let there else { return .done }
            let tasks = organizer.state.blockTasks[there.eventID], day = organizer.state.blockDays[there.eventID]
            return google(step) { answered in
                let queued = try CalendarAsker.$step.withValue(step.id) { try runtime.calendar.removeInBackground(there, done: { [weak self] error in
                    if error != nil { self?.organizer.state.blockTasks[there.eventID] = tasks; self?.organizer.state.blockDays[there.eventID] = day; self?.organizer.saveState() }
                    self?.organizer.forgetPlans(); answered(error); self?.organizer.render()
                }) }
                if !queued { try runtime.calendar.remove(there, scope: .this) }
                organizer.googleCache.removeAll { $0.eventID == there.eventID }; keep([], in: there)
                return queued
            }
        }
        guard let from, let there else {
            guard from == nil else { return .refused("«\(from!.title)» ya no está en el calendario") }
            if let there { keep(to.tasks ?? [], in: there); return .done }
            guard let fields = organizer.planEvent(to.title, from: to.due.day, to: to.until, mark: Self.blockURL + raw), let start = CalendarDates.parse(fields.start) else { return .refused("Ese día no existe") }
            var made: CalendarEvent?
            func note(_ event: CalendarEvent) {
                made = event; remember { $0.names[event.eventID] = .init(id: raw, start: start) }
                organizer.keepShown(event); keep(to.tasks ?? [], in: event)
            }
            return google(step) { answered in
                let write = { try runtime.calendar.createInBackground(fields, kind: "personal", done: { [weak self] error in
                    if error != nil, let made { self?.drop(made.eventID) }
                    self?.organizer.forgetPlans(); answered(error); self?.organizer.render()
                }) }
                guard let shown = try CalendarAsker.$step.withValue(step.id, operation: write) else { note(try runtime.calendar.create(fields, kind: "personal")); return false }
                note(shown); return true
            }
        }
        let old = (organizer.state.blockTasks[there.eventID] ?? []).map { SyncBlockTask(id: $0.taskID, title: "") }
        let new = to.merged(into: SyncReminder(id: to.id, title: there.title, due: from.due, until: from.until, tasks: old), from: from)
        var fields = there
        if from.title != to.title { fields.title = to.title }
        if from.due != to.due || from.until != to.until {
            guard let moved = organizer.planEvent(to.title, from: to.due.day, to: to.until) else { return .refused("Ese día no existe") }
            fields.start = moved.start; fields.end = moved.end
        }
        guard fields != there else { keep(new.tasks ?? [], in: there); return .done }
        return google(step) { answered in
            let queued = try CalendarAsker.$step.withValue(step.id) { try runtime.calendar.updateInBackground(there, to: fields, done: { [weak self] error in self?.organizer.forgetPlans(); answered(error); self?.organizer.render() }) }
            if !queued { try runtime.calendar.update(there, to: fields, scope: .this) }
            keep(new.tasks ?? [], in: there)
            return queued
        }
    }

    // MARK: Work

    private func startWork(_ id: String, _ at: Date, _ step: SyncStep) -> SyncResult {
        guard !step.ended else { return .done }
        let sessions = organizer.runtime
        if let open = organizer.openSession, open.phase == "paused", work()?.block == id {
            let from = min(at, now), until = step.until ?? now, left = work()?.remaining(at: now), late = now.timeIntervalSince(from) > Self.slack
            if late { _ = record(open.objective, from, until, event(id, begun: from), step.id) }
            do {
                try sessions.commands.resume(); begun()
                // What it did before this arrived is already part of what it had left.
                if late, let left { try? sessions.commands.retarget(endAtMs: now.addingTimeInterval(max(60, left - until.timeIntervalSince(from))).timeIntervalSince1970 * 1000, objective: nil) }
                return .done
            } catch { return .refused(Self.words(error)) }
        }
        // Goes on with the very session it paused or ended: the one of an undo, or one without a block.
        if step.undoes != nil || id.hasPrefix("session:") {
            do {
                if organizer.openSession == nil {
                    let block = event(id, begun: at)
                    guard let past = sessions.sessions.records().first(where: { Self.sessionID($0) == id }) ?? block.flatMap(organizer.finishedRecord) else { return .refused("Esa sesión ya no está") }
                    try sessions.commands.undoFinish(recordID: past.id)
                }
                if organizer.openSession?.phase == "paused" { try sessions.commands.resume() }
                return .done
            } catch { return .refused(Self.words(error)) }
        }
        guard var event = event(id, begun: at), var end = CalendarDates.parse(event.end) else { return .refused("El bloque ya no existe") }
        guard OrganizerPlan.isBlock(event, kind: organizer.runtime.calendar.workKind(event)) else { return .refused("Es un evento, no un bloque de trabajo") }
        let commands = organizer.runtime.commands, title = DesktopOrganizer.blockName(event, organizer.tasks), from = min(at, now)
        // Stopped on another day, while this Mac slept: what was worked counts. What was left is not of today, and the block does not grow to here. One
        // stopped today, though begun before midnight, still waits: so says the iPhone too.
        if let until = step.until, !calendar.isDate(until, inSameDayAs: now) { return record(title, from, until, event, step.id) }
        // The pauses this Mac slept through, one of them perhaps still going on, pushed it back: it has left what was planned and not worked.
        let start = CalendarDates.parse(event.start) ?? from, before = worked(event), stretch = step.until.map { max(0, $0.timeIntervalSince(from)) } ?? 0
        let left = end.timeIntervalSince(start) - before - stretch, stop = before > 0 || step.until != nil ? (step.until == nil ? from : now).addingTimeInterval(left) : end
        // It arrived when the block was already over: its hours count, and there is nothing left to start.
        if max(end, stop) <= now { return max(end, stop) > from ? record(title, from, step.until ?? max(end, stop), event, step.id) : .done }
        // With guests its end stays: each of them would get an email.
        if event.staysPut, end <= now { return step.until.map { record(title, from, $0, event, step.id) } ?? .refused("«\(title)» ya había terminado") }
        if stop.timeIntervalSince(end) > Self.slack, !event.staysPut {
            let longer = change(id, SyncSpan(start: start, end: end), SyncSpan(start: start, end: stop), step)
            guard longer == .done, let moved = self.event(id, near: start), let new = CalendarDates.parse(moved.end), new > now else { return longer == .done ? .refused("«\(title)» ya había terminado") : longer }
            event = moved; end = new
        }
        if now.timeIntervalSince(from) > Self.slack { _ = record(title, from, step.until ?? now, event, step.id) }
        let already = organizer.openSession.map { $0.phase == "running" && organizer.sessionBlock($0) == event.eventID } ?? false
        do {
            if let past = organizer.finishedRecord(for: event) {
                guard OrganizerPlan.resumable(past, end: end, now: now) else { return .refused("«\(title)» ya está terminado") }
                try commands.undoFinish(recordID: past.id); try commands.resume()
            } else { organizer.startBlock(event, focus: nil) }
        } catch { return .refused(Self.words(error)) }
        guard let open = organizer.openSession, open.phase == "running", organizer.sessionBlock(open) == event.eventID else { return .refused("No se pudo empezar «\(title)» en el Mac") }
        // Under way here already, by his hand: that stretch is not of this order.
        if !already { begun() }
        return .done
    }
    private func begun() { if let open = organizer.openSession { remember { $0.begun = ($0.begun ?? [:]).merging([open.id: now]) { $1 } } } }

    /// Seconds the ledger has in a block.
    private func worked(_ event: CalendarEvent) -> TimeInterval {
        organizer.runtime.sessions.records().reduce(0) { sum, record in
            guard let plan = PlannedEvents.event(record), plan.planKey == event.planKey || plan.eventID == event.eventID else { return sum }
            return sum + Self.closed(record).seconds
        }
    }

    /// Pause or end. The Mac's session stops now; the hours the client counted and the Mac did not (it was off, or never
    /// knew it started) are recorded too, and what the Mac counted past the end is taken away.
    private func stopWork(_ id: String, _ title: String, _ since: Date?, _ at: Date, _ step: SyncStep, end: Bool) -> SyncResult {
        let runtime = organizer.runtime, event = event(id, near: since)
        // The client's clock ahead of this one: the same length, up to now.
        let ahead = max(0, at.timeIntervalSince(now)), until = at.addingTimeInterval(-ahead), from = since?.addingTimeInterval(-ahead)
        let late = now.timeIntervalSince(until) > Self.slack
        if let open = organizer.openSession, organizer.sessionBlock(open).map({ $0 == event?.eventID ?? id }) ?? false || Self.sessionID(open) == id {
            // He went on with it here after that: it goes on, and nothing of it is taken away.
            if !late || !wentOn(open, after: until) { do {
                // Before anything of the session changes: cut here, the same order does it all again.
                if late { comeBack(open, until, ended: end) }
                if end { try runtime.commands.finish() } else if open.phase == "running" { try runtime.commands.pause() }
                if late, end { cut(open.id, until) }
                // Only a session that has ended can be cut: it ends, and is paused again where the iPhone paused it.
                else if late, counted(open, past: until) || idle(open, until) { try runtime.commands.finish(); cut(open.id, until); try? runtime.commands.undoFinish(recordID: open.id) }
            } catch { return .refused(Self.words(error)) } }
        } else if late, let past = event.flatMap(organizer.finishedRecord) ?? runtime.sessions.records().first(where: { Self.sessionID($0) == id }), !wentOn(past, after: until), counted(past, past: until) || idle(past, until) {
            // Without news of the iPhone it reached its end by itself, or he closed it here: the same, and closed by hand it is said.
            let said = comeBack(past, until, ended: end); cut(past.id, until)
            if end, !said, past.mode == "timer", past.elapsedMs < past.targetMs - 5000 {
                let at = calendar.dateComponents([.hour, .minute], from: until)
                organizer.shell?.notify("«\(past.objective.isEmpty ? "Deep work" : past.objective)» termina a la\(at.hour == 1 ? "" : "s") \(String(format: "%d:%02d", at.hour!, at.minute!)), como en el iPhone.")
            }
            // Another one may be going on here by now: that one stays.
            if !end, organizer.openSession == nil { try? runtime.commands.undoFinish(recordID: past.id) }
        }
        guard let from, until > from else { return .done }
        // Its start came alone, and what followed was written down as worked until this was known.
        if late, let event { for past in runtime.sessions.records() where counted(past, past: until) && ordered(past, of: event) && CalendarDates.parse(past.startedAt).map({ $0 >= from.addingTimeInterval(-1) }) == true {
            if CalendarDates.parse(past.startedAt).map({ until.timeIntervalSince($0) < 60 }) == true { _ = try? runtime.history.delete(id: past.id) } else { trim(past.id, until) }
        } }
        let result = record(title, from, until, event, step.id)
        // What he worked is always taken; if another session has those hours, it is said.
        if result == .done, let (made, holder) = short(id, SyncSpan(start: from, end: until), event, step.id), holder != nil { tell(title, made, holder) }
        return result
    }
    /// Ángel went on with it here after `until`: what it counted since is his. Either its last stretch began after, and not because a client said so
    /// (`begun`), or he did something else with it. One that reached its end by itself, or that this Mac paused on its own (asleep, restarted), says nothing
    /// of him; nor does something done almost at that same time, with two clocks.
    private func wentOn(_ record: SessionRecord, after until: Date) -> Bool {
        func after(_ date: Date) -> Bool { date.timeIntervalSince(until) > Self.slack }
        if let hand = memory.hand?[record.id], after(hand) { return true }
        guard let start = record.segments?.last(where: { $0.removed != true }).flatMap({ CalendarDates.parse($0.start) }), after(start) else { return false }
        return memory.begun?[record.id].map { abs($0.timeIntervalSince(start)) >= 60 } ?? true
    }
    func touched(_ session: String) { remember { $0.hand = ($0.hand ?? [:]).merging([session: now]) { $1 } } }
    /// Its last stretch was already going on then: what follows is of more.
    private func counted(_ record: SessionRecord, past until: Date) -> Bool {
        guard let last = record.segments?.last(where: { $0.removed != true }), let start = CalendarDates.parse(last.start) else { return false }
        return start <= until && (last.end.flatMap(CalendarDates.parse) ?? now) > until
    }
    /// Its last stretch began here on hearing of a start whose end, at `until`, had already come: nobody was working in it.
    private func idle(_ record: SessionRecord, _ until: Date) -> Bool {
        // Gone on with by hand on the Mac since, that stretch is Ángel's.
        guard let begun = memory.begun?[record.id], let last = record.segments?.last(where: { $0.removed != true }), let start = CalendarDates.parse(last.start), abs(start.timeIntervalSince(begun)) < 60 else { return false }
        // With nothing in it yet there is nothing to take away: the start and its end came together, and what follows goes on from here.
        guard (last.end.flatMap(CalendarDates.parse) ?? now).timeIntervalSince(start) > 5 else { return false }
        return until.timeIntervalSince(start) < 60
    }
    /// What it counted past `until` goes: the end of its last stretch, or all of it. Not the session, though nothing is left in it: that it is paused or
    /// ended is told by it.
    private func cut(_ id: String, _ until: Date) {
        guard let record = organizer.runtime.sessions.records().first(where: { $0.id == id }), idle(record, until), let index = record.segments?.lastIndex(where: { $0.removed != true }) else { return trim(id, until) }
        _ = try? organizer.runtime.history.deleteSegment(id: id, index: index, expected: record)
    }
    private func trim(_ id: String, _ until: Date) {
        guard let record = organizer.runtime.sessions.records().first(where: { $0.id == id }), let index = record.segments?.lastIndex(where: { $0.removed != true }),
              let segment = record.segments?[index], let start = CalendarDates.parse(segment.start), let end = segment.end.flatMap(CalendarDates.parse),
              end.timeIntervalSince(until) > Self.slack, until.timeIntervalSince(start) >= 60 else { return }
        _ = try? organizer.runtime.history.editSegment(id: id, index: index, expected: record, start: segment.start, end: CalendarDates.text(until), objective: record.objective)
    }

    /// «Lo hice»: the minutes nobody else has, and he is told of those another one does. Never at the cost of a session: it may be what he is doing now.
    private func logWork(_ id: String, _ title: String, _ span: SyncSpan, _ event: CalendarEvent?, _ step: SyncStep) -> SyncResult {
        // By this Mac's clock those hours are still going on.
        guard span.end <= now.addingTimeInterval(Self.slack) else { return .later("Esas horas aún no han pasado en el Mac") }
        let result = record(title, span.start, span.end, event, step.id)
        guard result == .done, let (made, holder) = short(id, span, event, step.id) else { return result }
        // Refused, what came with it in the same order would go back too: an iPhone not updated yet sends its task's «hecha» there.
        if made < 60, !step.others { return .refused(holder.map { "Esas horas ya están contadas en \($0)" } ?? "No se han podido apuntar esas horas") }
        tell(title, made, holder)
        return .done
    }
    /// Of the hours an order gives a block, the seconds that are in it and who has the rest; nil: it has them.
    private func short(_ block: String, _ span: SyncSpan, _ event: CalendarEvent?, _ step: String) -> (made: Double, holder: String?)? {
        var made = 0.0, held: [String: Double] = [:]
        for (record, stretches) in ledger() {
            let there = stretches.reduce(0) { $0 + max(0, min($1.end, span.end).timeIntervalSince(max($1.start, span.start))) }
            // Its own hours, measured or written down before, are in their block, though its event is not found; or in their session, that has none.
            let own = PlannedEvents.event(record).map { plan in memory.names[plan.eventID]?.id == block || event.map { plan.planKey == $0.planKey || plan.eventID == $0.eventID } ?? (plan.eventID == block) } ?? (Self.sessionID(record) == block)
            if own || record.id.hasPrefix(step + "@") { made += there } else if there > 0 { held[record.objective, default: 0] += there }
        }
        guard made < 60 && span.end.timeIntervalSince(span.start) >= 60 || held.values.reduce(0, +) > Self.slack else { return nil }
        return (made, held.max { $0.value < $1.value }.map { $0.key.isEmpty ? "otra sesión" : "«\($0.key)»" })
    }
    private func tell(_ title: String, _ made: Double, _ holder: String?) {
        let name = title.isEmpty ? "Deep work" : title
        organizer.shell?.notify(made < 60 ? "Las horas de «\(name)» no se han apuntado" + (holder.map { ": ya están contadas en \($0)." } ?? ".")
            : "De «\(name)» se han apuntado \(Int((made / 60).rounded())) min" + (holder.map { ": lo demás ya está contado en \($0)." } ?? "."))
    }

    /// Every session with its stretches; the open one, until now.
    private func ledger() -> [(SessionRecord, [DateInterval])] {
        let runtime = organizer.runtime
        return (runtime.sessions.records() + (runtime.sessions.snapshot().active.map { [$0] } ?? [])).map { record in
            guard let begun = CalendarDates.parse(record.startedAt) else { return (record, []) }
            let stop = record.phase == "running" ? now : record.endedAt.flatMap(CalendarDates.parse) ?? begun
            return (record, OrganizerPlan.worked(record, start: begun, end: max(begun, stop), now: now))
        }
    }
    /// Records the minutes of `start…end` that no session has, linked to their block. Asked again, there is nothing left to record.
    private func record(_ title: String, _ start: Date, _ end: Date, _ event: CalendarEvent?, _ id: String) -> SyncResult {
        let runtime = organizer.runtime, end = min(end, now)
        let taken = ledger().flatMap(\.1).sorted { $0.start < $1.start }
        var parts: [DateInterval] = [], cursor = Date(timeIntervalSince1970: start.timeIntervalSince1970.rounded(.up))
        func add(_ until: Date) {
            let until = Date(timeIntervalSince1970: until.timeIntervalSince1970.rounded(.down))
            if until.timeIntervalSince(cursor) >= 60 { parts.append(DateInterval(start: cursor, end: until)) }
        }
        for span in taken where span.end > cursor && span.start < end {
            add(span.start); cursor = Date(timeIntervalSince1970: max(cursor, span.end).timeIntervalSince1970.rounded(.up))
        }
        add(end)
        let name = String((title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Deep work" : title).prefix(180))
        var receipts: [HistoryReceipt] = []
        do {
            for part in parts {
                let own = id + "@\(Int(part.start.timeIntervalSince1970))"
                receipts.append(try runtime.history.register(ManualWork(id: own, start: CalendarDates.text(part.start), end: CalendarDates.text(part.end), kind: "deep", objective: name, elapsedMs: part.duration * 1000)))
                if let event { try? runtime.calendar.associate(sessionID: own, with: event, expectedPlanKey: nil) }
            }
        } catch {
            for receipt in receipts.reversed() { _ = try? runtime.history.undo(receipt) }
            return .refused(Self.words(error))
        }
        return .done
    }

    // MARK: Reminders

    /// «Que no se te olvide» lives in the «Deep Work» list of Apple Reminders, as the birthdays noted in the window.
    private func keep(_ reminder: SyncReminder, _ step: SyncStep) async -> SyncResult {
        // «Deshacer» of a delivery's «Hecho»: the same task, open again.
        if let known = organizer.tasks.item(id: reminder.id) { return known.completed || moving(reminder.id) ? await complete(reminder.id, false, step) : .done }
        guard organizer.services.destinations.contains(where: { $0.origin == .reminders }) else { return .refused("Da a Deep Work acceso a Recordatorios en el Mac") }
        return await create(reminder.id, reminder.title, reminder.due, DesktopOrganizer.remindersDestination, reminder.yearly ? TaskRepeat.yearly : nil, nil, step.id)
    }
    /// «Hecho» on a delivery completes its task: it is Ángel's, in Todoist or Notion. Only a yearly one («Quitar») and one that the order it undoes wrote down are deleted:
    /// an order can also have opened it again, and then it was there before.
    private func settle(_ reminder: SyncReminder, _ step: SyncStep) async -> SyncResult {
        guard let item = organizer.tasks.item(id: reminder.id) else { return .done }
        return item.repeats == TaskRepeat.yearly || made(reminder.id, by: step) ? await delete(reminder.id, step) : await complete(reminder.id, true, step)
    }
}

extension DesktopOrganizer {
    static func pauseKey(_ id: String, _ date: Date) -> String {
        "pause:\(id):\(Int(date.timeIntervalSince1970.rounded()))"
    }

    /// Keep a single owner for tasks and commands. Earlier pieces are only measured history.
    func calendarStretches(_ items: [PlannerItem], at now: Date) -> [PlannerItem] {
        let ids = Set(items.map(\.id))
        return items.flatMap { item -> [PlannerItem] in
            let cuts = item.pauses.filter { $0.duration >= 300 }
            guard item.kind == .block, let session = item.session, !cuts.isEmpty else { return [item] }
            var result: [PlannerItem] = [], cursor = session.start
            for cut in cuts {
                let key = Self.pauseKey(item.id, cut.start)
                if cursor < cut.start {
                    let span = DateInterval(start: cursor, end: cut.start)
                    let idle = item.pauses.filter { $0.start >= cursor && $0.end <= cut.start }.reduce(0) { $0 + $1.duration }
                    var earlier = PlannerItem(id: "before:" + key, kind: .session, title: item.title, start: cursor,
                        end: cut.start, depth: item.depth, session: span, realMinutes: Int((span.duration - idle) / 60))
                    earlier.stretches = item.stretches?.filter { $0.start >= cursor && $0.start < cut.start }
                    earlier.pauseOwner = item.id
                    result.append(earlier)
                }
                if !ids.contains("session:" + key) {
                    var gap = PlannerItem(id: key, kind: .event, title: state.pauseNames[key] ?? "Pausa", start: cut.start, end: cut.end)
                    gap.pauseOwner = item.id
                    gap.pauseName = state.pauseNames[key]
                    gap.openBreak = item.paused && cut.end == now
                    result.append(gap)
                }
                cursor = cut.end
            }
            var tail = item
            tail.stretches = item.stretches?.filter { $0.start >= cursor }
            tail.start = cursor
            tail.pauses.removeAll { $0.start < cursor }
            tail.session = session.end > cursor ? DateInterval(start: cursor, end: session.end) : nil
            tail.editable = false
            if item.active {
                switch item.countdown {
                case let .running(until): tail.end = max(until, now)
                case let .paused(left): tail.end = now.addingTimeInterval(max(0, left))
                case nil: break
                }
                tail.end = max(tail.end, cursor.addingTimeInterval(60))
            } else {
                tail.end = session.end
                tail.realMinutes = Int(max(0, session.end.timeIntervalSince(cursor) - tail.pauses.reduce(0) { $0 + $1.duration }) / 60)
            }
            if tail.end > cursor { result.append(tail) }
            return result
        }
    }

    @discardableResult func describePause(_ id: String, start: Date, from: String?, title: String, register: Bool) -> SyncResult {
        func failure(_ text: String) -> SyncResult { shell?.notify(text); return .refused(text) }
        let instant = now(), day = calendar.startOfDay(for: start)
        let range = DateInterval(start: day, duration: 26 * 3600)
        let plan = OrganizerPlan.items(read(range), now: instant)
        guard let item = plan.first(where: { $0.id == id && $0.kind == .block }),
              let cut = item.pauses.first(where: { $0.duration >= 300 && abs($0.start.timeIntervalSince(start)) < 1 }) else {
            return failure("La pausa ha cambiado. Vuelve a abrirla.")
        }
        let key = Self.pauseKey(id, cut.start)
        let clean = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        let name = clean.isEmpty ? nil : clean
        guard state.pauseNames[key] == from || state.pauseNames[key] == name else { return failure("La pausa se ha renombrado en otro dispositivo.") }
        if register {
            guard !(item.active && openSession?.phase == "paused" && cut.end == instant) else { return failure("Reanuda antes de registrar la pausa.") }
            let a = ceil(cut.start.timeIntervalSince1970), b = floor(cut.end.timeIntervalSince1970)
            do {
                try runtime.history.register(ManualWork(id: key, start: CalendarDates.text(Date(timeIntervalSince1970: a)),
                    end: CalendarDates.text(Date(timeIntervalSince1970: b)), kind: "deep", objective: name ?? "Trabajo", elapsedMs: (b - a) * 1000))
            } catch { return failure("No se pudo registrar la pausa. Comprueba si ya hay trabajo en esas horas.") }
        } else {
            let previous = state.pauseNames[key]
            state.pauseNames[key] = name
            guard saveState() else { state.pauseNames[key] = previous; return .refused("No se pudo guardar la pausa.") }
        }
        render()
        return .done
    }
}

extension DesktopOrganizer {
    @discardableResult func correctTime(_ id: String, _ from: PlannerStretch, _ start: Date, _ end: Date?) -> SyncResult {
        func fail(_ message: String) -> SyncResult { shell?.notify(message); return .refused(message) }
        let range = DateInterval(start: calendar.startOfDay(for: from.start), duration: 26 * 3600)
        let reading = read(range)
        guard let block = OrganizerPlan.items(reading, now: now()).first(where: { $0.id == id && !$0.guests }),
              let part = block.stretches?.first(where: { $0.session == from.session && $0.index == from.index }),
              let record = reading.records.first(where: { $0.id == from.session }) else { return fail("El tramo ya no está disponible.") }
        func same(_ a: Date?, _ b: Date?) -> Bool {
            guard let a, let b else { return a == b }
            return abs(a.timeIntervalSince(b)) < 0.001
        }
        if same(part.start, start), same(part.end, end) { return .done }
        guard same(part.start, from.start), same(part.end, from.end) else { return fail("El tramo ha cambiado. Vuelve a abrirlo.") }
        let old = part.end.map { Self.pauseKey(id, $0) }, new = end.map { Self.pauseKey(id, $0) }
        let name = old.flatMap { state.pauseNames[$0] }
        if let old, old != new, reading.records.contains(where: { $0.id == old }) {
            return fail("La pausa ya está registrada como trabajo.")
        }
        do {
            let receipt = try runtime.history.correctTime(expected: record, index: part.index, start: start, end: end)
            if let old, let new, old != new, let name {
                state.pauseNames[old] = nil; state.pauseNames[new] = name
                guard saveState() else {
                    state.pauseNames[old] = name; state.pauseNames[new] = nil
                    try runtime.history.undo(receipt)
                    return fail("No se pudo guardar la pausa.")
                }
            }
            render(); scheduleLog()
            offerUndo("Tiempo corregido") { [weak self] in
                guard let self else { return }
                try runtime.history.undo(receipt)
                if let old, let new, old != new, let title = state.pauseNames.removeValue(forKey: new) {
                    state.pauseNames[old] = title; saveState()
                }
                render(); scheduleLog()
            }
            return .done
        } catch { return fail("No se pudo ajustar el tramo. Comprueba las horas y que no se solape con otro trabajo.") }
    }
}
