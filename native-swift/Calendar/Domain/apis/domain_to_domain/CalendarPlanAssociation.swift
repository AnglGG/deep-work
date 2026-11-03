import Foundation

extension CalendarController {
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
