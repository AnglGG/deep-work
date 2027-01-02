import Foundation
import CalendarDomain
import PlannerUI
import RoutinesDomain
import SyncDomain
import TasksDomain
import TasksUI

/// The plans still ahead, as the calendar had them that minute.
struct PlansKept { var minute: Int, events: [CalendarEvent] }

/// A plan is something of his that takes whole days («Bilbao», the 7th; «Ana», from the 4th to the 6th): an all-day event of his own, over the days it
/// takes. What has to be done for it goes inside, as the tasks of a block (`OrganizerState.blockTasks`): it is Deep Work's, not the event's.
extension DesktopOrganizer {
    /// How far ahead one is looked for: a wedding is written down in winter for the summer. It is this Mac's copy of the calendar: nothing is asked for.
    static let plansAhead = 370

    static func isPlan(_ event: CalendarEvent, kind: String) -> Bool {
        event.allDay && event.ownedEditable && event.isOwn && !event.recurrent && !event.isSegment && !event.cancelled && !event.declined && kind != "hidden"
    }
    func isPlan(_ event: CalendarEvent) -> Bool { Self.isPlan(event, kind: runtime.calendar.workKind(event)) }

    /// Those that have not ended, the nearest first.
    func plans(_ now: Date) -> [CalendarEvent] {
        let minute = Self.minute(now), today = calendar.startOfDay(for: now)
        if plansKept?.minute != minute {
            let to = calendar.date(byAdding: .day, value: Self.plansAhead, to: today)!, query = runtime.calendar.events(in: CalendarRange(start: today, end: to))
            // Without an answer, the ones of before: a plan does not come and go with the network.
            plansKept = PlansKept(minute: minute, events: query.status == "ready" || plansKept == nil ? query.events.filter(isPlan) : plansKept!.events)
        }
        // Written while Google asks to sign in again, it is only there.
        var known = Dictionary(plansKept!.events.map { ($0.eventID, $0) }, uniquingKeysWith: { a, _ in a })
        for event in (reading.stale ? googleCache : []) + reading.events where isPlan(event) { known[event.eventID] = event }
        return known.values.filter { CalendarDates.parse($0.end).map { $0 > today } ?? false }.sorted { ($0.start, $0.eventID) < ($1.start, $1.eventID) }
    }
    func forgetPlans() { plansKept = nil }

    /// What is still to be done for it.
    func pending(_ plan: CalendarEvent) -> [String] { checklist(plan).filter { tasks.item(id: $0)?.completed == false } }

    /// The list's: each with its tasks, and where a row can go.
    func planColumn(_ now: Date) -> [TaskPlan] {
        plans(now).compactMap { event in
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
            return TaskPlan(id: event.eventID, title: event.title, when: Self.planDays(start, end, now: now, calendar: calendar), day: RoutineDays.key(start, calendar), tasks: checklist(event))
        }
    }
    /// «hoy», «jueves 7», «lun 4 a mié 6», «20 de febrero».
    static func planDays(_ start: Date, _ end: Date, now: Date, calendar: Calendar) -> String {
        let words = DateFormatter(); words.locale = Locale(identifier: "es_ES"); words.calendar = calendar; words.timeZone = calendar.timeZone
        let last = calendar.date(byAdding: .day, value: -1, to: end)!, today = calendar.startOfDay(for: now)
        let far = calendar.dateComponents([.day], from: today, to: start).day ?? 0 > 20
        if last > start {
            words.dateFormat = far ? "d MMM" : "EEE d"
            return words.string(from: start) + " a " + words.string(from: last)
        }
        if start == today { return "hoy" }
        if start == calendar.date(byAdding: .day, value: 1, to: today) { return "mañana" }
        words.dateFormat = far ? "d 'de' MMMM" : "EEEE d"
        return words.string(from: start)
    }

    /// As its orders name it (`SyncOp.setPlan`).
    func orderedPlan(_ event: CalendarEvent) -> SyncReminder? { try? orders().plan(event) }

    /// The event a plan is, in the calendar where his blocks go. `mark`: how the one who asked for it calls it.
    func planEvent(_ title: String, from first: String, to last: String?, mark: String = "") -> CalendarEvent? {
        guard let start = RoutineDays.date(first, calendar), let until = last == nil ? start : RoutineDays.date(last!, calendar), until >= start,
              let end = calendar.date(byAdding: .day, value: 1, to: until) else { return nil }
        var event = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: title, start: CalendarDates.text(start), end: CalendarDates.text(end))
        event.allDay = true; event.url = mark
        return event
    }

    /// Inside a plan, and only in that one. Put by hand somewhere before, now it is for that.
    func putInPlan(_ id: String, _ plan: CalendarEvent) {
        guard !checklist(plan).contains(id) else { shell?.notify("Ya está en «\(plan.title)»."); return }
        let lists = state.blockTasks, days = state.blockDays, placed = state.placed[id]
        for other in plans(now()) where other.eventID != plan.eventID { leavePlan(id, other.eventID) }
        if placed?.kind != .doing { state.placed[id] = nil }
        state.blockTasks[plan.eventID, default: []].append(BlockTask(taskID: id, minutes: 0)); noteBlockDay(plan.eventID, start: CalendarDates.parse(plan.start)); saveState(); render()
        offerUndo("En «\(plan.title)».") { [weak self] in
            guard let self else { return }
            leavePlan(id, runtime.calendar.currentID(plan.eventID))
            for (key, list) in lists where list.contains(where: { $0.taskID == id }) && state.blockTasks[key]?.contains(where: { $0.taskID == id }) != true {
                state.blockTasks[key] = (state.blockTasks[key] ?? []) + list.filter { $0.taskID == id }; state.blockDays[key] = days[key]
            }
            state.placed[id] = placed; saveState(); render()
        }
    }
    func leavePlan(_ id: String, _ plan: String) {
        guard var list = state.blockTasks[plan] else { return }
        list.removeAll { $0.taskID == id }
        state.blockTasks[plan] = list.isEmpty ? nil : list; if list.isEmpty { state.blockDays[plan] = nil }
        saveState()
    }
}
