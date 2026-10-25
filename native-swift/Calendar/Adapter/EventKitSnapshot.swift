import Foundation
import EventKit

extension EventKitBackend {
    func snapshot(_ event: EKEvent) -> CalendarEvent {
        var value = CalendarEvent(eventID: event.eventIdentifier ?? "", calendarID: event.calendar.calendarIdentifier,
            title: event.title ?? "Sin título", start: CalendarDates.text(event.startDate), end: CalendarDates.text(event.endDate))
        value.externalID = event.calendarItemExternalIdentifier ?? ""; value.calendarTitle = event.calendar.title
        value.seriesID = value.externalID.isEmpty ? value.eventID : value.externalID
        value.originalStart = CalendarDates.text(event.occurrenceDate ?? event.startDate)
        value.notes = event.notes ?? ""; value.url = event.url?.absoluteString ?? ""; value.location = event.location ?? ""
        value.allDay = event.isAllDay; value.recurrent = event.hasRecurrenceRules || event.isDetached || event.occurrenceDate != nil
        value.lastModified = event.lastModifiedDate.map(CalendarDates.text) ?? ""
        value.editable = event.calendar.allowsContentModifications
        value.isOwn = event.organizer == nil || event.organizer?.isCurrentUser == true
        value.hasOtherAttendees = event.attendees?.contains { !$0.isCurrentUser } ?? false
        value.cancelled = event.status == .canceled
        value.declined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
        return value
    }
}
