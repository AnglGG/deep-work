import Foundation

extension CalendarController {
    public func nextConflict(minutes: Int, excluding event: CalendarEvent? = nil) -> CalendarEvent? {
        let now = clock(), end = now.addingTimeInterval(Double(minutes) * 60)
        return upcoming.events.filter {
            !$0.isSegment && !$0.allDay && $0.occurrenceKey != event?.occurrenceKey && eventKind($0) != nil
                && (CalendarDates.parse($0.start) ?? .distantPast) > now
                && (CalendarDates.parse($0.start) ?? .distantFuture) < end
        }.min { $0.start < $1.start }
    }
}
