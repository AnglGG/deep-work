import Foundation

extension CalendarController {
    /// Revalidate at the boundary and deliver all plan metadata to Sessions' atomic start.
    public func preparedSession(_ expected: CalendarEvent, fromSchedule: Bool = false, minutes: Int? = nil, until limit: CalendarEvent? = nil, objective: String? = nil) throws -> PreparedSession {
        let plan = try prepareStart(expected, fromSchedule: fromSchedule, minutes: minutes, until: limit, objective: objective)
        let fields = try CalendarSyncFields([
            "plannedEvent": calendarValue(plan.plannedEvent),
            "calendarEvent": .object(["separate": .string("true")]),
            "calendarTarget": .string(settings.destination), "calendarPending": .bool(true)
        ])
        return PreparedSession(minutes: plan.minutes, kind: plan.kind, objective: plan.objective, metadata: fields,
            deadline: plan.limitEvent.flatMap { CalendarDates.parse($0.start) }.map { $0.timeIntervalSince1970 * 1000 })
    }
}
