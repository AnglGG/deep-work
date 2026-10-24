import Foundation

// Storage seam used by the isolated fixture, never a second product event owner.
public protocol CalendarBackend: AnyObject {
    var onChange: () -> Void { get set }
    func calendars() throws -> [CalendarOption]
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent]
    func save(_ value: CalendarEvent, replacing: CalendarEvent?) throws -> CalendarEvent
    func delete(_ value: CalendarEvent) throws
}
