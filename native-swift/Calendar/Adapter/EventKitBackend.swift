import Foundation
import EventKit

final class EventKitBackend: CalendarBackend {
    let store = EKEventStore()
    var observer: NSObjectProtocol?
    var onChange: () -> Void = {}
    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.onChange() }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    func calendars() throws -> [CalendarOption] {
        store.calendars(for: .event).map { CalendarOption(id: $0.calendarIdentifier, title: $0.title,
            source: $0.source.title, writable: $0.allowsContentModifications,
            isDefault:$0.calendarIdentifier == store.defaultCalendarForNewEvents?.calendarIdentifier) }
    }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        let calendars = calendarIDs.compactMap { store.calendar(withIdentifier: $0) }
        guard !calendars.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars)).map(snapshot)
    }
    func occurrence(_ expected: CalendarEvent) throws -> EKEvent {
        guard let calendar = store.calendar(withIdentifier: expected.calendarID), let date = CalendarDates.parse(expected.start) else {
            throw CalendarFailure.unavailable("El calendario ya no está disponible.")
        }
        let events = store.events(matching: store.predicateForEvents(withStart: date.addingTimeInterval(-1), end: date.addingTimeInterval(1), calendars: [calendar]))
        guard let event = events.first(where: { snapshot($0).occurrenceKey == expected.occurrenceKey }),
              snapshot(event).fingerprint == expected.fingerprint, snapshot(event).ownedWithoutGuests else {
            throw CalendarFailure.conflict("El evento cambió o tiene invitados; no se ha modificado.")
        }
        return event
    }
    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        let event = try expected.map(occurrence) ?? EKEvent(eventStore: store)
        if expected == nil {
            guard let calendar = store.calendar(withIdentifier: value.calendarID), calendar.allowsContentModifications else {
                throw CalendarFailure.unavailable("El calendario no permite crear eventos.")
            }
            event.calendar = calendar; event.alarms = []
        }
        event.title = value.title; event.startDate = CalendarDates.parse(value.start); event.endDate = CalendarDates.parse(value.end)
        event.notes = value.notes; event.url = URL(string: value.url)
        try store.save(event, span: .thisEvent, commit: true)
        return snapshot(event)
    }
    func delete(_ value: CalendarEvent) throws { try store.remove(occurrence(value), span: .thisEvent, commit: true) }
}

extension EventKitBackend: CalendarSourceIdentifying {
    func sourceIdentifier(calendarID: String) -> String? { store.calendar(withIdentifier: calendarID)?.source.sourceIdentifier }
}
