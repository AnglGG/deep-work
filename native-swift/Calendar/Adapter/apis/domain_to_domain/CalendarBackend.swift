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
    /// `CalendarService.outdated`.
    var outdated: String? { get }
    /// Its list was never read, and nobody is bringing it.
    var unlisted: Bool { get }
    /// `CalendarService.missing`.
    func missing(_ ids: [String]) -> CalendarGap?
    /// `CalendarService.current`.
    func current(_ id: String) -> String
    /// `CalendarService.lacking`.
    var lacking: Bool { get }
    var unsent: Bool { get }
    /// `saveInBackground` answers later (Google); otherwise it is `save` called at once.
    var savesInBackground: Bool { get }
    func saveInBackground(_ value: CalendarEvent, replacing: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void)
    /// A create shown at once (Google): returns the event as it now reads, final id included; `completion` brings
    /// Google's answer on the main queue. Nil: this store only creates synchronously.
    func createInBackground(_ value: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent?
    /// A delete shown at once (Google, with `savesInBackground`); `completion` on the main queue.
    func deleteInBackground(_ value: CalendarEvent, completion: @escaping (Error?) -> Void) throws
    /// Series update off the main thread (`scope` = `.following` or `.all`). False: synchronous only.
    func saveSeriesInBackground(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope,
                                completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> Bool
    /// Series delete off the main thread (`scope` = `.following` or `.all`). False: synchronous only.
    func deleteSeriesInBackground(_ occurrence: CalendarEvent, scope: CalendarScope,
                                  completion: @escaping (Error?) -> Void) throws -> Bool
    /// See `CalendarService`.
    var refusals: [CalendarRefusal] { get }
    func keepRefusal(_ id: String, for steps: [String])
    func waits(_ eventID: String) -> Bool
    var queueProblem: String? { get }
    /// What would be refused now of a series with a change still on its way (`fields` nil: it is deleted), to say it before asking anything.
    func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope>
    /// Triggers an immediate incremental sync (debounced unless `force` is true) and drains any pending outbox.
    func syncNow(force: Bool)
    /// Informs the backend whether the app window is actively visible (adapts background refresh cadence).
    func setForeground(_ foreground: Bool)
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
    public var outdated: String? { nil }
    public var unlisted: Bool { false }
    public func missing(_ ids: [String]) -> CalendarGap? { nil }
    public func current(_ id: String) -> String { id }
    public var lacking: Bool { false }
    public var unsent: Bool { false }
    public var savesInBackground: Bool { false }
    public func saveInBackground(_ value: CalendarEvent, replacing: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        completion(Result { try save(value, replacing: replacing) })
    }
    public func createInBackground(_ value: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent? { nil }
    public func deleteInBackground(_ value: CalendarEvent, completion: @escaping (Error?) -> Void) throws {
        do { try delete(value); completion(nil) } catch { completion(error) }
    }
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
