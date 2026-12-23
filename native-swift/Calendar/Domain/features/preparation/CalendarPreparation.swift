import Foundation

extension CalendarController {
    public func plannedMinutes(_ event: CalendarEvent) -> Int? {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), CalendarDates.valid(event) else { return nil }
        let minutes = end.timeIntervalSince(start) / 60
        return minutes > 0 && minutes <= 1440 ? max(1, Int(ceil(minutes))) : nil
    }
    public func prepareStart(_ expected: CalendarEvent, minutes chosen: Int? = nil, objective: String? = nil) throws -> PreparedCalendarStart {
        guard reading.snapshot().active == nil else { throw CalendarFailure.invalid("Termina la sesión actual para empezar otro bloque.") }
        refreshSchedule()
        var source = schedule
        // A block outside the schedule's day (the organizer never moves `range`, set at launch) is read in its own hours.
        if !source.events.contains(where: { $0.occurrenceKey == expected.occurrenceKey }),
           let start = CalendarDates.parse(expected.start), let end = CalendarDates.parse(expected.end), end > start {
            source = query(CalendarRange(start: start, end: end))
        }
        guard source.status == "ready" || source.gap != nil, let current = source.events.first(where: { $0.occurrenceKey == expected.occurrenceKey }),
              [current.eventID, current.externalID, current.calendarID, current.title, current.start, current.end, current.notes]
                == [expected.eventID, expected.externalID, expected.calendarID, expected.title, expected.start, expected.end, expected.notes],
              eventKind(current) != nil else { throw CalendarFailure.conflict("El evento ha cambiado. Revísalo antes de empezar.") }
        // Un bloque = una sesión: a block whose session was finished is reopened through Sessions (`undoFinish`, the
        // same record), never started again as a second session.
        guard !reading.records().contains(where: { record in record.phase == "finished" && record.source != "manual"
            && PlannedEvents.event(record)?.planKey == current.planKey }) else {
            throw CalendarFailure.invalid("Este bloque ya está terminado. Reanúdalo para seguir en la misma sesión.")
        }
        guard let minutes = chosen ?? plannedMinutes(current), (1...1440).contains(minutes) else { throw CalendarFailure.invalid("El bloque ya no tiene tiempo disponible.") }
        return PreparedCalendarStart(minutes: minutes, kind: workKind(current), plannedEvent: current, objective: objective ?? current.title)
    }
}
