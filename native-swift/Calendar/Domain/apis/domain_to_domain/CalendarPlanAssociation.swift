import Foundation

extension CalendarController {
    /// The link of work noted by hand to the block it was planned as. `separate`: another stretch of the same block, which
    /// Calendar keeps as an event of its own (the block already holds the first one).
    public static func plan(_ event: CalendarEvent, separate: Bool) throws -> CalendarSyncFields {
        var fields: [String: CalendarValue] = ["plannedEvent": try calendarValue(event)]
        if separate { fields["calendarEvent"] = .object(["separate": .string("true")]) }
        return try CalendarSyncFields(fields)
    }
    /// Changes only the local relationship; recorded time and provider event identities stay intact.
    public func associate(sessionID: String, with event: CalendarEvent?, expectedPlanKey: String?) throws {
        guard let record = (reading.records() + (reading.snapshot().active.map { [$0] } ?? [])).first(where: { $0.id == sessionID }) else {
            throw CalendarFailure.invalid("La sesión ya no está disponible.")
        }
        var fields = record.calendarSync?.values ?? [:]
        let previous = fields["plannedEvent"].flatMap { try? eventValue($0) }
        guard previous?.planKey == expectedPlanKey else { throw CalendarFailure.conflict("El vínculo ha cambiado. Actualiza el resumen.") }
        if let event {
            guard CalendarDates.valid(event), !event.isSegment, !event.allDay,
                  settings.visibleIDs.contains(event.calendarID), workKind(event) != "hidden" else {
                throw CalendarFailure.invalid("Elige un bloque visible con horario.")
            }
            fields["plannedEvent"] = try calendarValue(event)
        } else { fields.removeValue(forKey: "plannedEvent") }
        try metadata.updateCalendarMetadata(sessionID: sessionID, segmentIndex: nil, fields: CalendarSyncFields(fields))
        onChange(.selection)
    }
}
