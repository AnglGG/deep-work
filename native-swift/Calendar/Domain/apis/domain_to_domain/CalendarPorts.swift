import Foundation

public enum CalendarPermission: String, Sendable { case unknown, denied, restricted, writeOnly, fullAccess }
public enum CalendarChange: Sendable { case storeChanged, foreground, selection, synchronized }
public enum CalendarFailure: Error, LocalizedError {
    case invalid(String), conflict(String), permission, unavailable(String)
    public var errorDescription: String? {
        switch self {
        case .invalid(let text), .conflict(let text), .unavailable(let text): return text
        case .permission: return "Sin permiso. Activa el acceso completo en Ajustes del Sistema."
        }
    }
}
public protocol CalendarService: AnyObject {
    var permission: CalendarPermission { get }
    var onChange: (CalendarChange) -> Void { get set }
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void)
    func calendars() throws -> [CalendarOption]
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent]
    // Adapter revalidates identity/version/ownership at the actual write boundary.
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent
    func delete(_ expected: CalendarEvent) throws
}
// B3 connects this to Sessions' transactional history commands. No Calendar time owner.
public protocol CalendarSegmentEditing: AnyObject {
    func edit(sessionID: String, index: Int, title: String, start: String, end: String, expectedVersion: String) throws
    func delete(sessionID: String, index: Int, expectedVersion: String) throws
    func undo() throws
}
public struct PreparedCalendarStart: Sendable {
    public let minutes: Int, kind: String, plannedEvent: CalendarEvent
    public let limitEvent: CalendarEvent?
    public let objective: String
}
public struct CalendarRange: Equatable, Sendable {
    public let start: Date, end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}
public struct CalendarQuery: Sendable {
    public internal(set) var status = "off", error = "", warning = ""
    public internal(set) var events: [CalendarEvent] = []
    public internal(set) var updatedAt: Date?
    public init() {}
}
