import Foundation

extension CalendarController {
    public func plannedMinutes(_ event: CalendarEvent, now: Date? = nil) -> Int? {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), CalendarDates.valid(event) else { return nil }
        let minutes = end.timeIntervalSince(max(now ?? clock(), start)) / 60
        return minutes > 0 && minutes <= 1440 ? max(1, Int(ceil(minutes))) : nil
    }
    public var preparedEvent: CalendarEvent? {
        if reading.snapshot().active != nil { return lastPreparation }
        let candidate = upcoming.events.first { event in
            let outcome = settings.plans[event.planKey]?.object["outcome"]?.string
            return !event.isSegment && eventKind(event) == "focus" && !dismissed.contains(event.occurrenceKey)
                && outcome != "complete" && outcome != "missed"
                && (CalendarDates.parse(event.start) ?? .distantFuture) <= clock().addingTimeInterval(600)
                && plannedMinutes(event) != nil
        }
        lastPreparation = candidate; return lastPreparation
    }
    public func dismissPreparation() { if let event = preparedEvent { dismissed.insert(event.occurrenceKey); onChange(.selection) } }
    public var durationDetached: Bool { detached != nil && detached == preparedEvent?.occurrenceKey }
    public func restorePreparedDuration() { detached = nil; onChange(.selection) }
    public func detachDuration() { detached = preparedEvent?.occurrenceKey; onChange(.selection) }
    public func preparedObjective(_ current: String) -> String {
        guard reading.snapshot().active == nil else { return current }
        if let event = preparedEvent {
            if preparedKey != event.occurrenceKey {
                if preparedKey == nil { previousObjective = current }
                preparedKey = event.occurrenceKey; preparedTitle = event.title; return event.title
            }
            let result = current == preparedTitle ? event.title : current; preparedTitle = event.title; return result
        }
        if preparedKey != nil { preparedKey = nil; return current == preparedTitle ? previousObjective : current }
        return current
    }
    public func prepareStart(_ expected: CalendarEvent, fromSchedule: Bool = false) throws -> PreparedCalendarStart {
        guard reading.snapshot().active == nil else { throw CalendarFailure.invalid("Termina la sesión actual para empezar otro bloque.") }
        if fromSchedule { refreshSchedule() } else { refreshUpcoming() }
        let source = fromSchedule ? schedule : upcoming
        guard source.status == "ready", let current = source.events.first(where: { $0.occurrenceKey == expected.occurrenceKey }),
              [current.eventID, current.externalID, current.calendarID, current.title, current.start, current.end, current.notes]
                == [expected.eventID, expected.externalID, expected.calendarID, expected.title, expected.start, expected.end, expected.notes],
              eventKind(current) != nil else { throw CalendarFailure.conflict("El evento ha cambiado. Revísalo antes de empezar.") }
        let config = reading.snapshot().configuration
        let minutes = detached == current.occurrenceKey && !fromSchedule ? config.minutes
            : plannedMinutes(current) ?? (fromSchedule ? plannedMinutes(current, now: CalendarDates.parse(current.start)) : nil)
        guard let minutes else { throw CalendarFailure.invalid("El bloque ya no tiene tiempo disponible.") }
        return PreparedCalendarStart(minutes: minutes, kind: workKind(current), plannedEvent: current)
    }
    @inline(never) public var durationMinutes: Int { reading.snapshot().configuration.minutes }
    public func followingStart(minutes: Int) -> Date {
        let focus = preparedEvent
        return focus.flatMap { detached != $0.occurrenceKey ? CalendarDates.parse($0.end) : nil }
            ?? clock().addingTimeInterval(Double(minutes) * 60)
    }
    public func overlappingEvent(minutes: Int) -> CalendarEvent? {
        let focus = preparedEvent
        guard focus != nil || reading.snapshot().configuration.mode != "stopwatch" else { return nil }
        let end = focus.flatMap { detached != $0.occurrenceKey ? CalendarDates.parse($0.end) : nil }
            ?? clock().addingTimeInterval(Double(minutes) * 60)
        return upcoming.events.first { !$0.isSegment && $0.occurrenceKey != focus?.occurrenceKey && eventKind($0) != nil
            && (CalendarDates.parse($0.start) ?? .distantPast) >= clock() && (CalendarDates.parse($0.start) ?? .distantFuture) < end }
    }
    public func adjustedMinutes(before event: CalendarEvent) -> Int? {
        guard let start = CalendarDates.parse(event.start) else { return nil }
        let minutes = Int(floor(start.timeIntervalSince(clock()) / 60)) - 5
        return minutes > 0 ? minutes : nil
    }
}
