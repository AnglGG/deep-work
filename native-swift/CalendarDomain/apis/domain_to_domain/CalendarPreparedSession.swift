import Foundation

extension CalendarController {
    /// Revalidate at the boundary and deliver all plan metadata to Sessions' atomic start.
    public func preparedSession(_ expected: CalendarEvent, fromSchedule: Bool = false) throws -> PreparedSession {
        let plan = try prepareStart(expected, fromSchedule: fromSchedule)
        let fields = try CalendarSyncFields([
            "plannedEvent": calendarValue(plan.plannedEvent),
            "calendarEvent": .object(["separate": .string("true")]),
            "calendarTarget": .string(settings.destination), "calendarPending": .bool(true)
        ])
        return PreparedSession(minutes: plan.minutes, kind: plan.kind, objective: plan.plannedEvent.title, metadata: fields)
    }
}
