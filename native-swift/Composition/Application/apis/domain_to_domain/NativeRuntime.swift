import Foundation
import Sessions
import Infrastructure
import CalendarDomain

/// Main-executor composition. One document, one record owner, one serial Calendar drain.
public final class NativeRuntime {
    public let document: CompatibleDocument
    public let sessions: any SessionsAPI
    public let calendar: CalendarController
    public private(set) var history: (any SessionHistoryCommands)!
    public let commands: RuntimeCommands
    public let synchronization: RuntimeSynchronization
    public var onChange: () -> Void = {}
    public var onError: (Error) -> Void = { _ in }
    public init(directory: URL, clock: any SessionClock, service: any CalendarService) throws {
        document = CompatibleDocument.open(directory: directory)
        sessions = try makeSessions(storage: document.sessions(), clock: clock)
        calendar = try CalendarController(storage: document.calendarSettings(), deletions: document.calendarDeletions(),
            service: service, reading: sessions, metadata: sessions,
            clock: { Date(timeIntervalSince1970: clock.now / 1000) })
        synchronization = RuntimeSynchronization(reading: sessions, calendar: calendar, journal: document.historyJournal(), document: document)
        commands = RuntimeCommands(owner: sessions)
        history = try makeSessionHistory(reading: sessions) { [weak self] _ in self?.changed() }
        calendar.beforeSynchronization = { [weak synchronization] in try synchronization?.drainHistory() }
        commands.changed = { [weak self] in self?.changed() }
        // A write Google answers later ends in the same pass as any other change; its failures reach the same error path.
        calendar.requestSynchronization = { [weak self] in self?.changed() }
        calendar.onFailure = { [weak self] in self?.onError($0) }
    }
    public func replay() throws { try synchronization.synchronize(); onChange() }
    /// The screen first, the calendar right after it: a pause or a start is drawn before what it owes Google is worked out, and
    /// the several changes of one gesture owe it once. Nothing can be lost in between: each change left its receipt in the same
    /// write as itself, and `replay` picks up at the next launch what a crash left undone.
    public var drawsFirst = false
    private var owes = false
    func changed() {
        guard drawsFirst else { settle(); onChange(); return }
        onChange()
        guard !owes else { return }
        owes = true
        // After the frame of this turn.
        DispatchQueue.main.async { [weak self] in DispatchQueue.main.async { self?.settleNow() } }
    }
    private func settle() { do { try synchronization.synchronize() } catch { onError(error) } }
    /// What is owed, now (before the app goes to sleep or quits).
    public func settleNow() {
        guard owes else { return }
        owes = false; settle()
    }
}
