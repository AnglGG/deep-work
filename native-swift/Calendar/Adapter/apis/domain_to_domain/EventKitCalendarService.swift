import Foundation
import EventKit

public final class EventKitCalendarService: CalendarService {
    let authorization: () -> CalendarPermission
    let request: (@escaping (CalendarPermission) -> Void) -> Void
    let makeBackend: () -> any CalendarBackend
    var loaded: (any CalendarBackend)?
    var pending: DispatchWorkItem?
    public var onChange: (CalendarChange) -> Void = { _ in }
    public var permission: CalendarPermission { authorization() }
    /// Set by the Google factory: access is an OAuth sign-in that can expire («Reconectar Google»).
    public var signsIn = false
    public var refreshing: Bool { loaded?.refreshing ?? false }
    public var outdated: String? { loaded?.outdated }
    public func missing(_ ids: [String]) -> CalendarGap? { loaded?.missing(ids) }
    public func current(_ id: String) -> String { loaded?.current(id) ?? id }
    public var lacking: Bool { loaded?.lacking ?? false }
    public var unsent: Bool { loaded?.unsent ?? false }
    public var refusals: [CalendarRefusal] { loaded?.refusals ?? [] }
    public func keepRefusal(_ id: String, for steps: [String]) { loaded?.keepRefusal(id, for: steps) }
    public func waits(_ eventID: String) -> Bool { loaded?.waits(eventID) ?? false }
    public var queueProblem: String? { loaded?.queueProblem }
    public init() {
        authorization = Self.systemPermission
        request = { completion in
            let store = EKEventStore()
            store.requestFullAccessToEvents { _, _ in
                DispatchQueue.main.async { completion(Self.systemPermission()) }
            }
        }
        makeBackend = { EventKitBackend() }
    }
    public init(authorization: @escaping () -> CalendarPermission,
                request: @escaping (@escaping (CalendarPermission) -> Void) -> Void,
                makeBackend: @escaping () -> any CalendarBackend) {
        self.authorization = authorization; self.request = request; self.makeBackend = makeBackend
    }
    public func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) {
        if permission == .unknown { request(completion) } else { completion(permission) }
    }
    func backend() throws -> any CalendarBackend {
        guard permission == .fullAccess else { throw CalendarFailure.permission }
        return ensureBackend()
    }
    /// Allows queueing local creates/deletes into the durable outbox while Google asks to sign in again.
    func queueableBackend() throws -> any CalendarBackend {
        guard permission == .fullAccess || signsIn else { throw CalendarFailure.permission }
        return ensureBackend()
    }
    private func ensureBackend() -> any CalendarBackend {
        if loaded == nil {
            loaded = makeBackend()
            loaded?.onChange = { [weak self] in self?.changed() }
        }
        return loaded!
    }
    func changed() {
        pending?.cancel()
        let next = DispatchWorkItem { [weak self] in self?.onChange(.storeChanged) }
        pending = next; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: next)
    }
    public func calendars() throws -> [CalendarOption] { try backend().calendars() }
    public func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        guard end > start else { throw CalendarFailure.invalid("Intervalo no válido.") }
        guard !calendarIDs.isEmpty else { return [] }
        return try backend().read(start: start, end: end, calendarIDs: Array(Set(calendarIDs)))
    }
    static func systemPermission() -> CalendarPermission {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .fullAccess
        case .writeOnly: return .writeOnly
        case .notDetermined: return .unknown
        case .restricted: return .restricted
        default: return .denied
        }
    }
}
