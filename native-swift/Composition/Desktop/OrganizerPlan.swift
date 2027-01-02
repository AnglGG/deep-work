import Foundation
import CalendarDomain
import Sessions
import TasksDomain
import RoutinesDomain
import PlannerUI
import MotionSystem

/// Everything the planner draws for a range, read once per render.
struct OrganizerReading {
    var events: [CalendarEvent] = []
    var kinds: [String: String] = [:] // eventID → workKind
    var records: [SessionRecord] = []
    var tasks: [TaskItem] = []
    /// Session id → task id, for sessions started from a task row.
    var sessionTasks: [String: String] = [:]
    /// Google needs signing in again: `events` are the last ones read, shown «sin actualizar» and read-only.
    var stale = false
    /// Google has given every calendar of the range: without it, what looks free may not be.
    var ready = false
    /// Blocks whose session rewrote them in Google (the block became what was worked; later stretches are their own
    /// events): event id → the event as Google has it. `events` shows them as planned, so the block keeps its place,
    /// tasks, ↻ and attribution; writes to them are refused (`DesktopOrganizer.refusesWorked`).
    var worked: [String: CalendarEvent] = [:]
}

/// Builds planner items from calendar events and the session ledger. Plan = Google blocks,
/// real = the sessions' worked time, never derived from geometry.
enum OrganizerPlan {
    static let taskURL = "deepwork://task/"

    /// Block url: one task can own several blocks, so each carries its own suffix.
    static func blockURL(taskID: String) -> String { taskURL + taskID + "/" + UUID().uuidString.prefix(8).lowercased() }
    static func taskID(url: String) -> String? {
        // Asked for every event of every reading: byte by byte, since an address read from Google walks slowly letter by letter.
        guard url.utf8.starts(with: taskURL.utf8) else { return nil }
        let slash = UInt8(ascii: "/"), id = url.utf8.dropFirst(taskURL.utf8.count).drop { $0 == slash }.prefix { $0 != slash }
        return id.isEmpty ? nil : String(id)
    }

    static func isBlock(_ event: CalendarEvent, kind: String) -> Bool {
        // Time noted as lost on an app is an event, never a work block.
        guard !event.notes.contains(DesktopOrganizer.wasteMarker) else { return false }
        return taskID(url: event.url) != nil || (event.ownedEditable && ["deep", "shallow"].contains(kind)
            && !event.hasOtherAttendees && event.isOwn && !event.recurrent && event.eventType != "outOfOffice"
            && OrganizerPlan.isFocus(event))
    }
    /// Own Deep Work blocks without a task link (created before the organizer) keep the calendar's own rule.
    static func isFocus(_ event: CalendarEvent) -> Bool {
        let text = [event.location, event.notes, event.url].joined(separator: " ")
        return calls[text, or: { text.range(of: "meet\\.google\\.com|zoom\\.us|teams\\.", options: [.regularExpression, .caseInsensitive]) != nil }] == false
    }
    private static let calls = Remembered<String, Bool>(limit: 1024)

    /// `worked` are the ledger's effective segments (pauses and deleted segments left out); `start`–`end` is the
    /// whole span the planner draws.
    struct Session { var id: String; var blockID: String?; var taskID: String?; var start: Date; var end: Date; var kind: String; var title: String; var elapsed: TimeInterval; var plan: DateInterval?; var worked: [DateInterval]
        /// Registered afterwards (manual history), not timed live.
        var manual = false
        /// Paused now: its pause runs from its last worked stretch until now.
        var paused = false }

    /// Effective worked intervals of a record: its live segments, the running one up to now. A record without
    /// segments (older ledgers) counts its whole span.
    static func worked(_ record: SessionRecord, start: Date, end: Date, now: Date) -> [DateInterval] {
        guard let segments = record.segments, !segments.isEmpty else { return [DateInterval(start: start, end: end)] }
        return segments.compactMap { segment in
            guard segment.removed != true, let from = CalendarDates.parse(segment.start) else { return nil }
            let until = segment.end.flatMap(CalendarDates.parse) ?? (record.phase == "running" ? now : from.addingTimeInterval(segment.elapsedMs / 1000))
            return until > from ? DateInterval(start: from, end: until) : nil
        }
    }

    /// `within`: only what those days can show, with everything their blocks worked, whenever it was; the rest of the history
    /// is left out before working it out.
    static func sessions(_ reading: OrganizerReading, now: Date, blockIDs: [String: String], within: DateInterval? = nil) -> [Session] {
        let blocks = Set(blockIDs.values)
        return reading.records.compactMap { record in
            guard let start = CalendarDates.parse(record.startedAt) else { return nil }
            if let within, let ended = record.endedAt.flatMap(CalendarDates.parse), ended <= within.start || start >= within.end,
               PlannedEvents.event(record).map({ blockIDs[$0.planKey] == nil && !blocks.contains($0.eventID) }) ?? true { return nil }
            let running = record.endedAt == nil && ["running", "paused"].contains(record.phase)
            var end = running ? now : (record.endedAt ?? record.checkpointAt).flatMap(CalendarDates.parse) ?? start
            // A session stops where its work stopped: a pause at the end (still paused, or finished after it) is not session time.
            if let last = worked(record, start: start, end: end, now: now).map(\.end).max(), last > start { end = min(end, last) }
            guard end > start else { return nil }
            let worked = worked(record, start: start, end: end, now: now)
            // Nothing of it was work (`OrganizerSync.cut`): there is no time of its own to draw.
            guard !worked.isEmpty else { return nil }
            var blockID: String?, plan: DateInterval?
            if let event = PlannedEvents.event(record) {
                blockID = blockIDs[event.planKey] ?? event.eventID
                if let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start { plan = DateInterval(start: start, end: end) }
            }
            return Session(id: record.id, blockID: blockID, taskID: reading.sessionTasks[record.id], start: start, end: end,
                kind: record.kind, title: record.objective, elapsed: running ? worked.reduce(0) { $0 + $1.duration } : record.elapsedMs / 1000,
                plan: plan, worked: worked, manual: record.source == "manual", paused: record.endedAt == nil && record.phase == "paused")
        }
    }

    /// The gaps between worked stretches: a block's pauses (one under a minute was merged into its stretch on resume).
    static func pauses(_ worked: [DateInterval]) -> [DateInterval] {
        var gaps: [DateInterval] = [], end: Date?
        for span in worked.sorted(by: { $0.start < $1.start }) {
            if let end, span.start.timeIntervalSince(end) >= 60 { gaps.append(DateInterval(start: end, end: span.start)) }
            end = max(end ?? span.end, span.end)
        }
        return gaps
    }

    /// A finished block's session can be reopened (↻) while the block's hours last and its timer has time left.
    static func resumable(_ record: SessionRecord, end: Date?, now: Date) -> Bool {
        let at = now.timeIntervalSince1970 * 1000
        return record.phase == "finished" && record.mode == "timer" && record.elapsedMs < record.targetMs
            && end.map { now < $0 } == true && record.deadline.map { at < $0 } ?? true
    }

    static func items(_ reading: OrganizerReading, now: Date, within: DateInterval? = nil) -> [PlannerItem] {
        let tasks = Dictionary(reading.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var items: [PlannerItem] = [], planKeys: [String: String] = [:]
        for event in reading.events where !event.allDay && !event.isSegment && !event.cancelled && !event.declined {
            let kind = reading.kinds[event.eventID] ?? "deep"
            guard kind != "hidden", let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start else { continue }
            if isBlock(event, kind: kind) {
                let taskID = taskID(url: event.url), task = taskID.flatMap { tasks[$0] }
                items.append(PlannerItem(id: event.eventID, kind: .block, title: event.title, start: start, end: end,
                    depth: kind == "shallow" ? .shallow : .deep, editable: event.ownedEditable && !reading.stale, taskID: taskID,
                    source: task.map(OrganizerText.source), project: task.flatMap { $0.project.isEmpty ? nil : $0.project },
                    account: event.meetURL.isEmpty ? nil : "Meet", color: Theme.googleColor(event.colorID)))
                items[items.count - 1].guests = event.staysPut
                planKeys[event.planKey] = event.eventID
            } else {
                items.append(PlannerItem(id: event.eventID, kind: .event, title: event.title, start: start, end: end,
                    depth: kind == "shallow" ? .shallow : .deep, editable: event.ownedEditable && !reading.stale,
                    account: ((reading.stale ? ["Google · sin actualizar"] : [event.calendarTitle]) + (event.meetURL.isEmpty ? [] : ["Meet"]))
                        .filter { !$0.isEmpty }.joined(separator: " · ").nilIfEmpty,
                    color: reading.stale ? nil : Theme.googleColor(event.colorID), stale: reading.stale))
            }
        }
        let sessions = sessions(reading, now: now, blockIDs: planKeys, within: within)
        let blockIDs = Set(planKeys.values)
        // Blocks with a session open now, drawable or not yet (just started): no «Empezar» on them.
        let openBlocks = Set(reading.records.compactMap { record -> String? in
            guard record.endedAt == nil, ["running", "paused"].contains(record.phase), let event = PlannedEvents.event(record) else { return nil }
            return planKeys[event.planKey] ?? event.eventID
        })
        // Un bloque = una sesión: each block's finished session (its last), so the block shows ✓ and never ▶ again.
        var finishedRecords: [String: SessionRecord] = [:]
        for record in reading.records where record.phase == "finished" && record.source != "manual" {
            guard let event = PlannedEvents.event(record) else { continue }
            finishedRecords[planKeys[event.planKey] ?? event.eventID] = record
        }
        for index in items.indices where items[index].kind == .block {
            items[index].active = openBlocks.contains(items[index].id)
            defer {
                if !items[index].active, let record = finishedRecords[items[index].id] {
                    items[index].finished = true
                    items[index].resumable = resumable(record, end: items[index].end, now: now)
                }
            }
            let own = sessions.filter { $0.blockID == items[index].id }
            guard let first = own.min(by: { $0.start < $1.start }), let last = own.max(by: { $0.end < $1.end }) else { continue }
            // A finished session rewrites its block with the real hours; the outline keeps the plan it started from.
            // The latest session's plan (the open one, if any): it is the plan the last move or resize kept.
            if let plan = own.filter({ $0.plan != nil }).max(by: { $0.start < $1.start })?.plan { items[index].start = plan.start; items[index].end = plan.end }
            let ids = Set(own.map(\.id))
            items[index].stretches = reading.records.filter { ids.contains($0.id) }.flatMap { record in
                (record.segments ?? []).enumerated().compactMap { i, part -> PlannerStretch? in
                    guard part.removed != true, let start = CalendarDates.parse(part.start) else { return nil }
                    return PlannerStretch(session: record.id, index: i, start: start, end: part.end.flatMap(CalendarDates.parse))
                }
            }.sorted { $0.start < $1.start }
            items[index].session = DateInterval(start: first.start, end: last.end)
            // Real time: what its sessions worked, pauses out.
            items[index].realMinutes = Int(own.flatMap(\.worked).reduce(0) { $0 + $1.duration } / 60)
            var stretches = own.flatMap(\.worked)
            // The first frame after Seguir has no elapsed work yet. Keep the just-ended gap.
            if items[index].active, let live = reading.records.first(where: { record in
                record.phase == "running" && own.contains { $0.id == record.id }
            }), let since = live.since.map({ Date(timeIntervalSince1970: $0 / 1000) }),
               since <= now, since > last.end {
                stretches.append(DateInterval(start: since, duration: 0))
            }
            items[index].pauses = pauses(stretches)
            items[index].manual = own.allSatisfy(\.manual)
            // Still working past its hour: the block ends where the work is.
            if items[index].active { items[index].end = max(items[index].end, min(now, last.end)) }
            // The pause under way, from where the work stopped until now.
            if own.contains(where: \.paused), let stopped = own.flatMap(\.worked).map(\.end).max(), now > stopped {
                items[index].pauses.append(DateInterval(start: stopped, end: now))
            }
        }
        for session in sessions where session.blockID.map({ !blockIDs.contains($0) }) ?? true {
            let task = session.taskID.flatMap { tasks[$0] }
            items.append(PlannerItem(id: "session:" + session.id, kind: .session, title: task?.title ?? session.title,
                start: session.start, end: session.end, depth: session.kind == "shallow" ? .shallow : .deep,
                session: DateInterval(start: session.start, end: session.end), realMinutes: Int(session.elapsed / 60),
                taskID: session.taskID, source: task.map(OrganizerText.source)))
        }
        // A planned block a meeting landed on: marked, never moved on its own («Reajustar»).
        let meetings = items.filter { $0.kind == .event }
        for index in items.indices where items[index].kind == .block && items[index].editable && !items[index].active && items[index].session == nil && items[index].start > now {
            items[index].clash = meetings.contains { $0.start < items[index].end && items[index].start < $0.end }
        }
        return items
    }

    /// All-day events of `reading` for the planner's compact all-day strip above the grid.
    static func allDayItems(_ reading: OrganizerReading) -> [PlannerItem] {
        reading.events.compactMap { event in
            guard event.allDay, !event.isSegment, !event.cancelled, !event.declined else { return nil }
            let kind = reading.kinds[event.eventID] ?? "deep"
            guard kind != "hidden", let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start else { return nil }
            return PlannerItem(id: event.eventID, kind: isBlock(event, kind: kind) ? .block : .event, title: event.title,
                               start: start, end: end, depth: kind == "shallow" ? .shallow : .deep,
                               editable: event.ownedEditable && !reading.stale,
                               color: reading.stale ? nil : Theme.googleColor(event.colorID), stale: reading.stale)
        }
    }

    static func clip(_ intervals: [DateInterval], _ range: DateInterval) -> [DateInterval] {
        intervals.compactMap { $0.intersection(with: range) }.filter { $0.duration > 0 }
    }
}

extension OrganizerPlan {
    /// The deadline flags of the visible days: open tasks with a deadline (Todoist `deadline`, never `due`), amber
    /// when the task is one of today's at risk. Read-only: nothing here writes or moves a deadline.
    static func deadlines(_ tasks: [TaskItem], range: DateInterval, atRisk: Set<String>, calendar: Calendar) -> [PlannerDeadlineFlag] {
        var days: [String: Date] = [:], day = calendar.startOfDay(for: range.start)
        while day < range.end { days[RoutineDays.key(day, calendar)] = day; day = calendar.date(byAdding: .day, value: 1, to: day)! }
        return tasks.compactMap { task in
            guard !task.completed, let key = task.deadline, let day = days[key] else { return nil }
            return PlannerDeadlineFlag(id: task.id, day: day, title: task.title, source: OrganizerText.source(task), atRisk: atRisk.contains(task.id))
        }
    }
}

enum OrganizerText {
    /// «45 min», «2 h», «1 h 30».
    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h " + String(format: "%02d", rest)
    }
    /// Origin named with text, as the task column names it.
    static func source(_ task: TaskItem) -> String { source(origin: task.origin) }
    static func source(origin: TaskOrigin) -> String {
        switch origin {
        case .todoist: "Todoist"
        case .reminders: "Recordatorios"
        case let .notion(workspace, _):
            ["personal", ""].contains(workspace.lowercased()) ? "Notion"
                : "Notion " + workspace.prefix(1).uppercased() + workspace.dropFirst()
        }
    }

    /// «Proyecto · Origen» everywhere a task is named with where it lives (card, picker, notch), the same as the
    /// bandeja: a Notion workspace named like the project is not repeated («Bazar · Notion»).
    /// `project` is the configured project (Ajustes › Proyectos); without one it reads as the bandeja does,
    /// origin first then its list («Todoist · Personal»).
    static func place(_ task: TaskItem, project: String?) -> String {
        guard let project else { return [self.source(task), task.project].filter { !$0.isEmpty }.joined(separator: " · ") }
        var source = self.source(task)
        if case let .notion(workspace, _) = task.origin,
           workspace.trimmingCharacters(in: .whitespaces).lowercased() == project.trimmingCharacters(in: .whitespaces).lowercased() {
            source = "Notion"
        }
        return [project, source].joined(separator: " · ")
    }

    /// The undo notice of a row edit: what happened to the task («Para mañana en Todoist.», «Eliminada en Todoist.»).
    static func editNotice(_ changes: [TaskChange], source: String, today: Date, calendar: Calendar) -> String {
        func key(_ offset: Int) -> String {
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        }
        let what: String
        if changes.contains(.delete) { what = "Eliminada" }
        else if changes.contains(.setLabel(TaskLabels.someday, add: true)) { what = "Más tarde, sin fecha" }
        else if changes.contains(.setLabel(TaskLabels.waiting, add: true)) { what = "A Esperando a alguien" }
        else if changes.count == 1, case let .setPriority(value) = changes[0] { what = value == 4 ? "Sin prioridad" : "Prioridad \(value)" }
        else if changes.count <= 3, let due = changes.lazy.compactMap({ change -> TaskDue?? in
            if case let .setDue(due) = change { return .some(due) } else { return nil } }).first,
            changes.allSatisfy({ if case .setDue = $0 { true } else if case .setLabel(_, false) = $0 { true } else { false } }) {
            switch due?.date {
            case nil: what = "Sin fecha"
            case key(0): what = "Para hoy"
            case key(1): what = "Para mañana"
            default: what = "Fecha cambiada"
            }
        } else if changes.allSatisfy({ if case .setLabel(_, false) = $0 { true } else { false } }) { what = "Sin fecha" }
        else { what = "Guardada" }
        return "\(what) en \(source)."
    }
}
