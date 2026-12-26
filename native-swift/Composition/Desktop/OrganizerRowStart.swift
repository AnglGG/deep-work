import Foundation
import Sessions
import CalendarDomain

/// A task can join the block in progress or prepare a new one.
extension DesktopOrganizer {
    var runningBlock: CalendarEvent? {
        openSession.flatMap(workBlock)
    }

    /// The session keeps its own plan even if Google later rejects the event. Never edit a missing event.
    func workBlock(_ session: SessionRecord) -> CalendarEvent? {
        guard let id = sessionBlock(session) else { return nil }
        if let live = event(id) ?? todayEvents.first(where: { $0.eventID == id }) ?? googleCache.first(where: { $0.eventID == id }) {
            return live
        }
        guard state.blockTasks[id] != nil, var plan = PlannedEvents.event(session) else { return nil }
        plan.eventID = id; plan.editable = false
        return plan
    }

    func discardUnstartedChecklist(_ id: String) {
        guard state.blockTasks[id] != nil, openSession.flatMap(sessionBlock) != id,
              !runtime.sessions.records().contains(where: { PlannedEvents.event($0)?.eventID == id }) else { return }
        state.blockTasks[id] = nil; state.blockDays[id] = nil; saveState()
    }

    func currentBlock(containing ids: [String], in events: [CalendarEvent]? = nil) -> CalendarEvent? {
        guard !ids.isEmpty else { return nil }
        return (events ?? knownEvents).first { event in
            guard event.ownedEditable, !event.allDay, !event.isSegment else { return false }
            let kind = runtime.calendar.workKind(event)
            return kind != "hidden" && OrganizerPlan.isBlock(event, kind: kind)
                && inProgress(event) && ids.allSatisfy { alreadyAssigned($0, to: event) }
        }
    }

    func switchToTask(_ id: String) -> Bool {
        guard let block = runningBlock, tasks.item(id: id)?.completed == false else { return false }
        focusDrop(id, inBlock: block)
        return true
    }
}
