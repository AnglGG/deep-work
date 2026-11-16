import Foundation
import Sessions
import Infrastructure
import CalendarDomain
import Progress

/// Main-executor composition. One document, one record owner, one serial Calendar drain.
public final class NativeRuntime {
    public let document: CompatibleDocument
    public let sessions: any SessionsAPI
    public let calendar: CalendarController
    public let progress: ProgressController
    public private(set) var history: (any SessionHistoryCommands)!
    public let commands: RuntimeCommands
    public let synchronization: RuntimeSynchronization
    public var onChange: () -> Void = {}
    public var onError: (Error) -> Void = { _ in }
    public init(directory: URL, clock: any SessionClock, service: any CalendarService) throws {
        document = CompatibleDocument.open(directory: directory)
        let store = document.sessions()
        sessions = try makeSessions(storage: store, clock: clock)
        let segments = RuntimeSegmentEditing(reading: sessions)
        calendar = try CalendarController(storage: document.calendarSettings(), deletions: document.calendarDeletions(),
            service: service, reading: sessions, metadata: sessions, segmentEditing: segments, recording: segments,
            clock: { Date(timeIntervalSince1970: clock.now / 1000) })
        progress = ProgressController(reading: sessions, storage: document.progressSettings(), exporter: store,
            now: { Date(timeIntervalSince1970: clock.now / 1000) })
        synchronization = RuntimeSynchronization(reading: sessions, calendar: calendar, journal: document.historyJournal(), document: document)
        commands = RuntimeCommands(owner: sessions)
        history = try makeSessionHistory(reading: sessions) { [weak self] _ in self?.changed() }
        segments.history = history
        segments.entries = { [weak calendar] in calendar?.segments ?? [] }
        calendar.beforeSynchronization = { [weak synchronization] in try synchronization?.drainHistory() }
        commands.changed = { [weak self] in self?.changed() }
        // A write Google answers later ends in the same pass as any other change; its failures reach the same error path.
        calendar.requestSynchronization = { [weak self] in self?.changed() }
        calendar.onFailure = { [weak self] in self?.onError($0) }
    }
    public func replay() throws { try synchronization.synchronize(); onChange() }
    func changed() {
        do { try synchronization.synchronize() } catch { onError(error) }
        onChange()
    }
}
