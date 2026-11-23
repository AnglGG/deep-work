import Foundation

extension CalendarController {
    /// Revalidate at the boundary and deliver all plan metadata to Sessions' atomic start.
    /// `rewritesPlan`: the block becomes what was worked (the organizer's blocks): its first stretch rewrites the block
    /// itself, so a pause ends it there and each later stretch is its own event; nothing is written twice. Only for an
    /// own block without guests that does not repeat; any other keeps the plan intact beside separate stretches.
    public func preparedSession(_ expected: CalendarEvent, fromSchedule: Bool = false, minutes: Int? = nil, until limit: CalendarEvent? = nil,
                                objective: String? = nil, rewritesPlan: Bool = false) throws -> PreparedSession {
        let plan = try prepareStart(expected, fromSchedule: fromSchedule, minutes: minutes, until: limit, objective: objective)
        let block = plan.plannedEvent
        let rewrites = rewritesPlan && block.ownedWithoutGuests && !block.recurrent && !block.calendarID.isEmpty
        var values: [String: CalendarValue] = [
            "plannedEvent": try calendarValue(block),
            "calendarTarget": .string(rewrites ? block.calendarID : settings.destination), "calendarPending": .bool(true)
        ]
        if !rewrites { values["calendarEvent"] = .object(["separate": .string("true")]) }
        let fields = try CalendarSyncFields(values)
        return PreparedSession(minutes: plan.minutes, kind: plan.kind, objective: plan.objective, metadata: fields,
            deadline: plan.limitEvent.flatMap { CalendarDates.parse($0.start) }.map { $0.timeIntervalSince1970 * 1000 })
    }
}
