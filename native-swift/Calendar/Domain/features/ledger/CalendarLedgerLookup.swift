import Foundation

extension CalendarController {
    func findLedgerEvent(_ item: CalendarLedgerItem, desired: CalendarEvent) throws -> CalendarEvent? {
        let reference = item.fields["calendarEvent"]?.object ?? [:], plan = plannedEvent(item)
        let options = try service.calendars()
        // Written when it had another id, it is the same calendar.
        let target = service.current(plan?.calendarID ?? reference["calendarID"]?.string ?? desired.calendarID)
        guard options.contains(where: { $0.id == target }) else { throw CalendarFailure.unavailable("El calendario no existe; la operación queda pendiente.") }
        let dates = [desired.start, desired.end, reference["writtenStart"]?.string, reference["writtenEnd"]?.string,
                     plan?.start, plan?.end].compactMap { $0 }.compactMap(CalendarDates.parse)
        guard let start = dates.min(), let end = dates.max() else { throw CalendarFailure.invalid("Intervalo de sincronización no válido.") }
        let events = try service.read(start: start.addingTimeInterval(-1), end: max(end,start.addingTimeInterval(1)).addingTimeInterval(1), calendarIDs: [target])
        let marker = events.first { $0.url == desired.url && $0.calendarID == target }
        if plan == nil, let marker { return marker }
        let id = plan?.eventID ?? reference["eventID"]?.string ?? ""
        let external = plan?.externalID ?? reference["externalID"]?.string ?? ""
        let candidates = events.filter { $0.calendarID == target && ((!id.isEmpty && $0.eventID == id) || (!external.isEmpty && $0.externalID == external)) }
        let occurrence = reference["occurrenceKey"]?.string
        if let occurrence, let exact = candidates.first(where: { $0.occurrenceKey == occurrence }) { return exact }
        let expectedStart = plan?.originalStart.isEmpty == false ? plan?.originalStart : plan?.start ?? reference["originalStart"]?.string ?? reference["writtenStart"]?.string
        // The app closed before Google answered: the block may be already as it was asked.
        let attempted = item.fields["calendarAttempt"].flatMap { try? eventValue($0) }
        return candidates.first { event in
            let current = event.originalStart.isEmpty ? event.start : event.originalStart
            return CalendarDates.parse(current) == expectedStart.flatMap(CalendarDates.parse)
                || matchesWritten(event, reference: reference) || attempted.map { sameContent(event, $0) } == true
        }
    }
    func validateLedger(_ current: CalendarEvent, item: CalendarLedgerItem, desired: CalendarEvent) throws {
        guard current.ownedWithoutGuests else { throw CalendarFailure.conflict("Solo lectura: evento ajeno, con invitados o con sala.") }
        let reference = item.fields["calendarEvent"]?.object ?? [:]
        let attempted = item.fields["calendarAttempt"].flatMap { try? eventValue($0) }
        guard matchesWritten(current, reference: reference) || sameContent(current, desired)
            || attempted.map({ sameContent(current, $0) }) == true
            || plannedEvent(item).map({ sameContent(current, $0) }) == true else {
            throw CalendarFailure.conflict("Conflicto: el evento cambió en Calendario; no se ha sobrescrito.")
        }
    }
}
