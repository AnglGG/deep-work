import Foundation

public enum CalendarPermission: String, Sendable { case unknown, denied, restricted, writeOnly, fullAccess }
public enum CalendarChange: Sendable { case storeChanged, foreground, selection, synchronized }
public enum CalendarFailure: Error, LocalizedError {
    case invalid(String), conflict(String), permission, unavailable(String)
    /// The first read is still on its way (it arrives with a change notice); nothing failed.
    case loading
    public var errorDescription: String? {
        switch self {
        case .invalid(let text), .conflict(let text), .unavailable(let text): return text
        case .permission: return "Sin permiso. Activa el acceso completo en Ajustes del Sistema."
        case .loading: return "Cargando el calendario…"
        }
    }
}
/// Who asks for the write being made: a step («order/0», «order/0/back») of an order from another device or from Claude, or "", Ángel in the
/// window. It goes to disk with the change, so a refusal finds who asked for it also after the app has been closed.
public enum CalendarAsker {
    @TaskLocal public static var step = ""
    /// What is being created is an event taken away, brought back: its id. While its removal is on its way it waits, and if the calendar kept it
    /// nothing is created: that one answers instead.
    @TaskLocal public static var instead: String?
    public static func order(_ step: String) -> String { String(step.prefix { $0 != "/" }) }
}
/// A change Google refused when whoever asked for it was no longer waiting (the app had been closed). Kept until it is told.
public struct CalendarRefusal: Equatable, Sendable {
    public enum Change: Sendable { case create, change, remove }
    public let id: String, change: Change
    /// As it was asked for, and as it was before.
    public let event: CalendarEvent, before: CalendarEvent?
    public let reason: String
    /// Whom to tell, as `CalendarAsker` said.
    public let steps: [String]
    /// The ids of the events that were bringing it back and were not made (`CalendarAsker.instead`).
    public let copies: [String]
    /// Google has said it with the app open: whoever asked for it has just been told.
    public let live: Bool
    public init(id: String, change: Change, event: CalendarEvent, before: CalendarEvent?, reason: String, steps: [String], copies: [String] = [], live: Bool = false) {
        self.id = id; self.change = change; self.event = event; self.before = before; self.reason = reason; self.steps = steps; self.copies = copies; self.live = live
    }
}
/// What keeps this Mac's calendars from being named: macOS does not answer (for a while), or it gives none (until he does something).
/// `withheld`: it gives none either, but they are known to be of another account, so nothing of Google's is in doubt.
public enum CalendarGap: Sendable { case silent, unavailable, withheld }
public protocol CalendarService: AnyObject {
    var permission: CalendarPermission { get }
    var onChange: (CalendarChange) -> Void { get set }
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void)
    func calendars() throws -> [CalendarOption]
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent]
    // Adapter revalidates identity/version/ownership at the actual write boundary.
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent
    func delete(_ expected: CalendarEvent) throws
    /// A change to an occurrence's series (BloqueGestos 6): «Este y los siguientes» or «Todos».
    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent
    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws
    /// Whether one occurrence of a series can be changed or deleted on its own (Google can; EventKit here cannot).
    var editsOccurrences: Bool { get }
    /// Access comes from an account sign-in (Google OAuth) that can expire or be revoked: losing it asks to reconnect
    /// (`CalendarQuery.status == "signin"`) instead of a system permission.
    var signsIn: Bool { get }
    /// Saved events are on screen while Google is read again (launch): «Sincronizando…».
    var refreshing: Bool { get }
    /// Why some of the calendars shown are only an old copy that nobody is bringing up to date; nil when none is.
    var outdated: String? { get }
    /// Why these chosen calendars, absent from the list, may be there under another id; nil: they are gone.
    func missing(_ ids: [String]) -> CalendarGap?
    /// The id that a calendar has now in the list: Google's is one by its own and another by the one macOS gives its copy.
    func current(_ id: String) -> String
    /// The last read could not have some of what it was asked for, and nobody is bringing it.
    var lacking: Bool { get }
    /// Some change of this Mac has not reached the service yet, also one left by an earlier launch.
    var unsent: Bool { get }
    /// The service sends `saveInBackground` without holding its caller (Google). Others keep the synchronous `save`.
    var savesInBackground: Bool { get }
    /// Same write as `save`, answered later: `completion` runs on the main queue, never inside this call's wait.
    func saveInBackground(_ fields: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void)
    /// A create that reads at once with its final id (Google); `completion` brings the answer on the main queue, after
    /// this call returns. Nil: the service only creates synchronously (`save`).
    func createInBackground(_ fields: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent?
    /// A delete that reads at once (Google); `completion` on the main queue, after this call returns. False: use `delete`.
    func deleteInBackground(_ expected: CalendarEvent, completion: @escaping (Error?) -> Void) throws -> Bool
    /// Series update off the main thread (`.following` or `.all`). False: use synchronous `saveSeries`.
    func saveSeriesInBackground(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope,
                                completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> Bool
    /// Series delete off the main thread (`.following` or `.all`). False: use synchronous `deleteSeries`.
    func deleteSeriesInBackground(_ occurrence: CalendarEvent, scope: CalendarScope,
                                  completion: @escaping (Error?) -> Void) throws -> Bool
    /// Refused changes nobody has been told of, also from before the app was last closed. Only once their calendar has been read again: until then
    /// what Google kept may be missing here.
    var refusals: [CalendarRefusal] { get }
    /// Who is still to be told of one; nobody: it is forgotten.
    func keepRefusal(_ id: String, for steps: [String])
    /// A change of that event has left, or waits to, and Google has not answered.
    func waits(_ eventID: String) -> Bool
    /// Why what waits for Google may not be on disk, or could not be read from it; nil: it is all right.
    var queueProblem: String? { get }
    /// What would be refused now of a series with a change still on its way (`fields` nil: it is deleted), to say it before asking anything.
    func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope>
    /// Requests an immediate incremental delta sync and outbox drain.
    func syncNow(force: Bool)
    /// Tells the service whether the app is in foreground (for adaptive polling cadence).
    func setForeground(_ foreground: Bool)
}
/// «Solo este / Este y los siguientes / Todos».
public enum CalendarScope: String, Sendable, CaseIterable { case this, following, all }
extension CalendarService {
    public func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        throw CalendarFailure.invalid("Los cambios de serie se hacen en Calendario de macOS.")
    }
    public func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws {
        throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.")
    }
    public var editsOccurrences: Bool { false }
    public var signsIn: Bool { false }
    public var refreshing: Bool { false }
    public var outdated: String? { nil }
    public func missing(_ ids: [String]) -> CalendarGap? { nil }
    public func current(_ id: String) -> String { id }
    public var lacking: Bool { false }
    public var unsent: Bool { false }
    public var savesInBackground: Bool { false }
    public func saveInBackground(_ fields: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        completion(Result { try save(fields, replacing: expected) })
    }
    public func createInBackground(_ fields: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent? { nil }
    public func deleteInBackground(_ expected: CalendarEvent, completion: @escaping (Error?) -> Void) throws -> Bool { false }
    public func saveSeriesInBackground(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope,
                                       completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> Bool { false }
    public func deleteSeriesInBackground(_ occurrence: CalendarEvent, scope: CalendarScope,
                                         completion: @escaping (Error?) -> Void) throws -> Bool { false }
    public var refusals: [CalendarRefusal] { [] }
    public func keepRefusal(_ id: String, for steps: [String]) {}
    public func waits(_ eventID: String) -> Bool { false }
    public var queueProblem: String? { nil }
    public func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope> { [] }
    public func syncNow(force: Bool) {}
    public func setForeground(_ foreground: Bool) {}
}
public struct PreparedCalendarStart: Sendable {
    public let minutes: Int, kind: String, plannedEvent: CalendarEvent
    public let objective: String
}
public struct CalendarRange: Equatable, Sendable {
    public let start: Date, end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}
public struct CalendarQuery: Sendable {
    /// off · loading · ready · error · signin (Google needs signing in again; `reconnect` runs the OAuth flow).
    public internal(set) var status = "off", error = "", warning = ""
    public internal(set) var events: [CalendarEvent] = []
    public internal(set) var updatedAt: Date?
    /// Ready with the saved events while Google is read again in the background.
    public internal(set) var syncing = false
    /// Why some of its events are only an old copy (`CalendarService.outdated`).
    public internal(set) var outdated: String?
    /// With «error»: Google was read and what is missing is this Mac's. Its events are good, and the day is not a whole one.
    public internal(set) var gap: CalendarGap?
    public init() {}
}
