import Foundation
import CalendarDomain
import Sessions
import TasksDomain
import ActivityDomain
import RoutinesDomain
import PlannerUI
import MotionSystem

/// Everything the planner draws for a range, read once per render.
struct OrganizerReading {
    var events: [CalendarEvent] = []
    var kinds: [String: String] = [:] // eventID → workKind
    var records: [SessionRecord] = []
    var routines: [RoutineOccurrence] = []
    var streaks: [String: Int] = [:]
    var usage: [UsageInterval] = []
    var tasks: [TaskItem] = []
    /// Session id → task id, for sessions started from a task row.
    var sessionTasks: [String: String] = [:]
    /// Google needs signing in again: `events` are the last ones read, shown «sin actualizar» and read-only.
    var stale = false
    /// What counts as distraction in a deep block, and the apps allowed per block («Permitir aquí»).
    var distractions = DistractionList.standard
    var allowed: [String: [String]] = [:]
    /// Blocks whose session rewrote them in Google (the block became what was worked; later stretches are their own
    /// events): event id → the event as Google has it. `events` shows them as planned, so the block keeps its place,
    /// tasks, ↻ and attribution; writes to them are refused (`DesktopOrganizer.refusesWorked`).
    var worked: [String: CalendarEvent] = [:]
}

/// Builds planner items from calendar events, the session ledger, routines and usage. Plan = Google blocks,
/// real = sessions with iPhone time taken out (UsageAttribution), never derived from geometry.
enum OrganizerPlan {
    static let taskURL = "deepwork://task/"

    /// Block url: one task can own several blocks, so each carries its own suffix.
    static func blockURL(taskID: String) -> String { taskURL + taskID + "/" + UUID().uuidString.prefix(8).lowercased() }
    static func taskID(url: String) -> String? {
        guard url.hasPrefix(taskURL) else { return nil }
        return url.dropFirst(taskURL.count).split(separator: "/").first.map(String.init)
    }

    static func isBlock(_ event: CalendarEvent, kind: String) -> Bool {
        // Time noted as lost on an app is an event, never a work block.
        guard !event.notes.contains(DesktopOrganizer.wasteMarker) else { return false }
        return taskID(url: event.url) != nil || (event.ownedWithoutGuests && ["deep", "shallow"].contains(kind)
            && !event.hasOtherAttendees && event.isOwn && !event.recurrent && event.eventType != "outOfOffice"
            && OrganizerPlan.isFocus(event))
    }
    /// Own Deep Work blocks without a task link (created before the organizer) keep the calendar's own rule.
    static func isFocus(_ event: CalendarEvent) -> Bool {
        let text = [event.location, event.notes, event.url].joined(separator: " ")
        return text.range(of: "meet\\.google\\.com|zoom\\.us|teams\\.", options: [.regularExpression, .caseInsensitive]) == nil
    }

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

    static func sessions(_ reading: OrganizerReading, now: Date, blockIDs: [String: String]) -> [Session] {
        reading.records.compactMap { record in
            guard let start = CalendarDates.parse(record.startedAt) else { return nil }
            let running = record.endedAt == nil && ["running", "paused"].contains(record.phase)
            var end = running ? now : (record.endedAt ?? record.checkpointAt).flatMap(CalendarDates.parse) ?? start
            // A session stops where its work stopped: a pause at the end (still paused, or finished after it) is not session time.
            if let last = worked(record, start: start, end: end, now: now).map(\.end).max(), last > start { end = min(end, last) }
            guard end > start else { return nil }
            let worked = worked(record, start: start, end: end, now: now)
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

    static func items(_ reading: OrganizerReading, now: Date) -> [PlannerItem] {
        let tasks = Dictionary(reading.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let iphone = IntervalIndex(reading.usage.filter { $0.device == .iphone }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) })
        var items: [PlannerItem] = [], blocks: [UsageBlock] = [], planKeys: [String: String] = [:]
        for event in reading.events where !event.allDay && !event.isSegment && !event.cancelled && !event.declined {
            let kind = reading.kinds[event.eventID] ?? "deep"
            guard kind != "hidden", let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start else { continue }
            if isBlock(event, kind: kind) {
                let taskID = taskID(url: event.url), task = taskID.flatMap { tasks[$0] }
                items.append(PlannerItem(id: event.eventID, kind: .block, title: event.title, start: start, end: end,
                    depth: kind == "shallow" ? .shallow : .deep, editable: event.ownedEditable && !reading.stale, taskID: taskID,
                    source: task.map(OrganizerText.source), project: task.flatMap { $0.project.isEmpty ? nil : $0.project },
                    account: event.meetURL.isEmpty ? nil : "Meet", color: Theme.googleColor(event.colorID)))
                blocks.append(UsageBlock(id: event.eventID, start: start, end: end)); planKeys[event.planKey] = event.eventID
            } else {
                items.append(PlannerItem(id: event.eventID, kind: .event, title: event.title, start: start, end: end,
                    depth: kind == "shallow" ? .shallow : .deep, editable: event.ownedEditable && !reading.stale,
                    account: ((reading.stale ? ["Google · sin actualizar"] : [event.calendarTitle]) + (event.meetURL.isEmpty ? [] : ["Meet"]))
                        .filter { !$0.isEmpty }.joined(separator: " · ").nilIfEmpty,
                    color: reading.stale ? nil : Theme.googleColor(event.colorID), stale: reading.stale))
            }
        }
        let sessions = sessions(reading, now: now, blockIDs: planKeys)
        let attribution = UsageAttribution(sessions: sessions.flatMap { session in
                session.worked.map { UsageSession(id: session.id, blockID: session.blockID, start: $0.start, end: $0.end) } },
            blocks: blocks, intervals: reading.usage)
        let usage = Dictionary(attribution.blocks.map { ($0.blockID, $0) }, uniquingKeysWith: { a, _ in a })
        let blockIDs = Set(blocks.map(\.id))
        let used = UsageIndex(reading.usage)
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
            guard let first = own.min(by: { $0.start < $1.start }), let last = own.max(by: { $0.end < $1.end }) else {
                let phone = usage[items[index].id]?.iphone ?? 0
                items[index].iPhoneMinutes = Int(phone / 60)
                items[index].iPhone = iphone.clip(DateInterval(start: items[index].start, end: items[index].end))
                // Without a session «Lo hecho» is what was used inside the block up to now.
                if items[index].start < now {
                    done(&items[index], spans: [DateInterval(start: items[index].start, end: min(items[index].end, now))], used: used, reading: reading)
                }
                continue
            }
            let span = DateInterval(start: first.start, end: last.end)
            // A finished session rewrites its block with the real hours; the outline keeps the plan it started from.
            // The latest session's plan (the open one, if any): it is the plan the last move or resize kept.
            if let plan = own.filter({ $0.plan != nil }).max(by: { $0.start < $1.start })?.plan { items[index].start = plan.start; items[index].end = plan.end }
            items[index].session = span
            items[index].realMinutes = Int((usage[items[index].id]?.real ?? 0) / 60)
            items[index].iPhoneMinutes = Int((usage[items[index].id]?.iphone ?? 0) / 60)
            items[index].iPhone = iphone.clip(span)
            items[index].pauses = pauses(own.flatMap(\.worked))
            // The pause under way, from where the work stopped until now.
            if own.contains(where: \.paused), let stopped = own.flatMap(\.worked).map(\.end).max(), now.timeIntervalSince(stopped) >= 60 {
                items[index].pauses.append(DateInterval(start: stopped, end: now))
            }
            done(&items[index], spans: own.flatMap(\.worked), used: used, reading: reading)
        }
        for session in sessions where session.blockID.map({ !blockIDs.contains($0) }) ?? true {
            let span = DateInterval(start: session.start, end: session.end)
            // Phone time counts only inside worked segments; pauses are not the session's.
            let phone = iphone.clip(span), phoneSeconds = session.worked.flatMap { iphone.clip($0) }.reduce(0) { $0 + $1.duration }
            let task = session.taskID.flatMap { tasks[$0] }
            var item = PlannerItem(id: "session:" + session.id, kind: .session, title: task?.title ?? session.title,
                start: session.start, end: session.end, depth: session.kind == "shallow" ? .shallow : .deep, session: span,
                iPhone: phone, realMinutes: Int(max(0, session.elapsed - phoneSeconds) / 60), iPhoneMinutes: Int(phoneSeconds / 60),
                taskID: session.taskID, source: task.map(OrganizerText.source))
            done(&item, spans: session.worked, used: used, reading: reading, allowedKey: session.id)
            if session.manual {
                // Registered afterwards: the hours Ángel declared, whole. Phone use and distraction are not guessed into it.
                item.iPhone = []; item.iPhoneMinutes = 0; item.realMinutes = Int(session.elapsed / 60)
                item.distraction = []; item.distractionSummary = nil; item.distractionUses = []
            }
            items.append(item)
        }
        for routine in reading.routines {
            items.append(PlannerItem(id: routineItemID(routine), kind: .routine, title: routine.title, start: routine.start,
                end: routine.end, editable: false, done: routine.done, streak: reading.streaks[routine.routineID]))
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

    /// «Lo hecho» of a block or session: its apps (Mac and iPhone), and in a deep one the distraction, painted and
    /// summed («25 de 60 min en TikTok/Instagram»). Apps allowed for the block are named but never a distraction.
    static func done(_ item: inout PlannerItem, spans: [DateInterval], used: UsageIndex, reading: OrganizerReading, allowedKey: String? = nil) {
        guard let start = spans.map(\.start).min(), let end = spans.map(\.end).max(), end > start else { return }
        let report = DistractionReport(spans: spans, intervals: used.overlapping(DateInterval(start: start, end: end)),
            list: reading.distractions, allowed: Set(reading.allowed[allowedKey ?? item.id] ?? []), deep: item.depth == .deep)
        item.apps = report.apps.compactMap { app in
            let minutes = Int((app.seconds / 60).rounded())
            return minutes > 0 ? PlannerApp(name: app.name, minutes: minutes, iPhone: app.iPhone, distraction: app.distraction) : nil
        }
        item.distraction = report.spans
        item.distractionSummary = report.summary
        // Under half a minute a use is noise: it still counts in the minutes, but is not listed or counted.
        item.distractionUses = report.uses.filter { $0.end.timeIntervalSince($0.start) >= 30 }
            .map { PlannerUse(name: $0.name, start: $0.start, end: $0.end, iPhone: $0.iPhone) }
    }

    /// Usage sorted once per reading, so each block takes only the uses that reach it.
    struct UsageIndex {
        let intervals: [UsageInterval]
        let reach: [Date]
        init(_ values: [UsageInterval]) {
            intervals = values.sorted { $0.start < $1.start }
            var latest = Date.distantPast
            reach = intervals.map { latest = max(latest, $0.end); return latest }
        }
        func overlapping(_ range: DateInterval) -> [UsageInterval] {
            var low = 0, high = intervals.count
            while low < high { let middle = (low + high) / 2; if intervals[middle].start < range.end { low = middle + 1 } else { high = middle } }
            var hits: [UsageInterval] = []
            var k = low - 1
            while k >= 0, reach[k] > range.start { if intervals[k].end > range.start { hits.append(intervals[k]) }; k -= 1 }
            return hits.reversed()
        }
    }

    static func routineItemID(_ occurrence: RoutineOccurrence) -> String { "routine:" + occurrence.routineID + "|" + occurrence.day }
    static func routine(itemID: String) -> (id: String, day: String)? {
        guard itemID.hasPrefix("routine:") else { return nil }
        let parts = itemID.dropFirst("routine:".count).split(separator: "|", maxSplits: 1).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    static func clip(_ intervals: [DateInterval], _ range: DateInterval) -> [DateInterval] {
        intervals.compactMap { $0.intersection(with: range) }.filter { $0.duration > 0 }
    }

    /// iPhone intervals sorted once per reading: each block or session clips only the intervals that reach its
    /// range (a month has thousands), and gets them in the reading's order, as `clip` gives them.
    struct IntervalIndex {
        let intervals: [DateInterval]
        /// Positions ordered by start; `reach[k]` is the latest end among the first k + 1.
        let order: [Int]
        let reach: [Date]
        init(_ intervals: [DateInterval]) {
            self.intervals = intervals
            order = intervals.indices.sorted { intervals[$0].start != intervals[$1].start ? intervals[$0].start < intervals[$1].start : $0 < $1 }
            var latest = Date.distantPast
            reach = order.map { latest = max(latest, intervals[$0].end); return latest }
        }
        func clip(_ range: DateInterval) -> [DateInterval] {
            var low = 0, high = order.count
            while low < high { let middle = (low + high) / 2; if intervals[order[middle]].start < range.end { low = middle + 1 } else { high = middle } }
            var hits: [Int] = []
            var k = low - 1
            while k >= 0, reach[k] > range.start { if intervals[order[k]].end > range.start { hits.append(order[k]) }; k -= 1 }
            return OrganizerPlan.clip(hits.sorted().map { intervals[$0] }, range)
        }
    }

    /// The activity strip: stretches of real use, each with its apps by minutes used, in two lanes. Each lane is built
    /// from its own device's intervals, so the Mac keeps the time the iPhone overlapped (`UsageAttribution` still
    /// decides what counts as work). The Mac joins switches into readable stretches; the iPhone is drawn to scale,
    /// joining only pauses up to `ActivityTimeline.joinGap`. Grouped day by day, so a stretch past midnight counts in
    /// each day only its own minutes.
    static func activity(_ reading: OrganizerReading, range: DateInterval, calendar: Calendar) -> [PlannerActivity] {
        var days: [DateInterval] = [], start = range.start
        while start < range.end {
            let end = min(range.end, calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start)) ?? range.end)
            days.append(DateInterval(start: start, end: end)); start = end
        }
        let mac = reading.usage.filter { $0.device == .mac }, phone = reading.usage.filter { $0.device == .iphone }
        return days.flatMap { day -> [PlannerActivity] in
            let macSegments = ActivityTimeline.segments(mac, in: day, distractions: reading.distractions)
            // The pause is joined only when drawing (`blocks`), so the apps' minutes leave it out.
            let phoneSegments = ActivityTimeline.segments(phone, in: day, distractions: reading.distractions, joinGap: 0)
            return ActivityTimeline.blocks(macSegments).map { lane($0, segments: macSegments, iPhone: false) }
                + ActivityTimeline.blocks(phoneSegments, gap: ActivityTimeline.joinGap, minimum: 0).map { lane($0, segments: phoneSegments, iPhone: true) }
        }
    }

    private static func lane(_ block: ActivityBlock, segments: [ActivitySegment], iPhone: Bool) -> PlannerActivity {
        // A distraction app keeps its own hours in the stretch, so «Pérdida de tiempo · App» notes only its time; on the
        // iPhone every app does, so its lane never notes the pauses it joins for drawing.
        let apps = block.apps.map { app in PlannerApp(name: app.name, minutes: Int((app.seconds / 60).rounded()),
            iPhone: app.device == .iphone, distraction: app.category == .distraction,
            spans: app.category != .distraction && !iPhone ? [] : segments.filter { $0.name == app.name && $0.device == app.device
                && $0.start < block.end && $0.end > block.start }.map { DateInterval(start: max($0.start, block.start), end: min($0.end, block.end)) }) }
        // Apps used under half a minute are left out of the list (the most used one always stays).
        return PlannerActivity(start: block.start, end: block.end, apps: apps.enumerated().filter { $0.offset == 0 || $0.element.minutes > 0 }.map(\.element),
                               distraction: block.distraction, iPhone: iPhone,
                               usedMinutes: Int((block.apps.reduce(0) { $0 + $1.seconds } / 60).rounded()))
    }

    /// «Semana · Repaso» figures of one period, from blocks, the session ledger, routines and usage totals.
    /// `planned`: `items(reading, now:)` when the caller already has them.
    static func figures(_ reading: OrganizerReading, range: DateInterval, now: Date, completed: Int, planned: [PlannerItem]? = nil) -> PlannerReview.Figures {
        let items = (planned ?? self.items(reading, now: now)).filter { $0.start >= range.start && $0.start < range.end }
        let deepPlanned = items.filter { $0.kind == .block && $0.depth == .deep }.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) }
        let real = items.filter { ($0.kind == .block || $0.kind == .session) && $0.depth == .deep }
        let totals = UsageTotals(intervals: reading.usage, range: range)
        let routines = items.filter { $0.kind == .routine && $0.start <= now }
        var projects: [String: (source: String?, minutes: Int)] = [:]
        for item in real where item.realMinutes > 0 {
            let name = item.project ?? item.title
            projects[name, default: (item.source, 0)].minutes += item.realMinutes
        }
        return PlannerReview.Figures(deepPlanned: deepPlanned, deepReal: real.reduce(0) { $0 + $1.realMinutes }, tasksDone: completed,
            iPhone: Int((totals.devices[.iphone] ?? 0) / 60), routinesDone: routines.filter(\.done).count, routinesTotal: routines.count,
            projects: projects.map { PlannerReview.Project(name: $0.key, source: $0.value.source, minutes: $0.value.minutes) }
                .sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }.prefix(5).map { $0 })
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

    /// The undo notice of a row edit: what happened to the task («Para mañana en Todoist.», «Eliminada en Todoist.»).
    static func editNotice(_ changes: [TaskChange], source: String, today: Date, calendar: Calendar) -> String {
        func key(_ offset: Int) -> String {
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        }
        let what: String
        if changes.contains(.delete) { what = "Eliminada" }
        else if changes.contains(.setLabel(TaskLabels.someday, add: true)) { what = "A Algún día" }
        else if changes.contains(.setLabel(TaskLabels.waiting, add: true)) { what = "A Esperando a alguien" }
        else if changes.count == 1, case let .setPriority(value) = changes[0] { what = value == 4 ? "Sin prioridad" : "Prioridad \(value)" }
        else if changes.count <= 3, let due = changes.lazy.compactMap({ change -> TaskDue?? in
            if case let .setDue(due) = change { return .some(due) } else { return nil } }).first,
            changes.allSatisfy({ if case .setDue = $0 { true } else if case .setLabel(_, false) = $0 { true } else { false } }) {
            switch due?.date {
            case nil: what = "A la bandeja"
            case key(0): what = "Para hoy"
            case key(1): what = "Para mañana"
            default: what = "Fecha cambiada"
            }
        } else if changes.allSatisfy({ if case .setLabel(_, false) = $0 { true } else { false } }) { what = "A la bandeja" }
        else { what = "Guardada" }
        return "\(what) en \(source)."
    }
}
