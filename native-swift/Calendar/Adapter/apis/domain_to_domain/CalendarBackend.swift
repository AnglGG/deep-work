import Foundation

// Storage seam used by the isolated fixture, never a second product event owner.
public protocol CalendarBackend: AnyObject {
    var onChange: () -> Void { get set }
    func calendars() throws -> [CalendarOption]
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent]
    func save(_ value: CalendarEvent, replacing: CalendarEvent?) throws -> CalendarEvent
    func delete(_ value: CalendarEvent) throws
    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent
    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws
    var editsOccurrences: Bool { get }
    /// A read is being revalidated in the background while saved events are shown («Sincronizando…»).
    var refreshing: Bool { get }
}
extension CalendarBackend {
    public func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        throw CalendarFailure.invalid("Los cambios de serie se hacen en Calendario de macOS.")
    }
    public func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws {
        throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.")
    }
    public var editsOccurrences: Bool { false }
    public var refreshing: Bool { false }
}
