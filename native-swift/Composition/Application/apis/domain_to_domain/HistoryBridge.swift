import Foundation
import Sessions

/// Narrow local API; the runtime remains the sole owner of records and effects.
public final class HistoryBridge {
    public struct Snapshot: Codable {
        public let id: String, objective: String, kind: String, note: String, startedAt: String, version: String
        public let endedAt: String?
        public let calendarConflicts: Int
        public let pendingHistory: Bool?
    }
    public enum Failure: Error { case unavailable, conflict, invalidFields, overlap }
    private let runtime: NativeRuntime
    private var versions: [String: SessionRecord] = [:]
    public init(runtime: NativeRuntime) { self.runtime = runtime }
    private func record(_ id: String) throws -> SessionRecord {
        guard let value = runtime.sessions.records().first(where: { $0.id == id }) else { throw Failure.unavailable }
        return value
    }
    private func snapshot(_ record: SessionRecord) throws -> Snapshot {
        if versions.count >= 128 { versions.removeAll() }
        let version = UUID().uuidString
        versions[version] = record
        let pending = try? runtime.document.historyJournal().pendingHistoryMutations()
        return Snapshot(id: record.id, objective: record.objective, kind: record.kind, note: record.result ?? "",
                        startedAt: record.startedAt, version: version, endedAt: record.endedAt,
                        calendarConflicts: runtime.calendar.syncConflicts.filter { $0.sessionID == record.id }.count,
                        pendingHistory: pending?.contains { $0.before?.id == record.id || $0.after?.id == record.id })
    }
    public func read(id: String) throws -> Snapshot {
        // The answer names what the calendar said of this record, and the calendar may mark it: what is owed goes first.
        runtime.settleNow()
        return try snapshot(record(id))
    }
    public func edit(id: String, version: String, objective: String, kind: String, note: String) throws -> Snapshot {
        guard UUID(uuidString: id) != nil, ["deep", "shallow"].contains(kind),
              objective.count <= 180, note.utf8.count <= 16384 else { throw Failure.invalidFields }
        let before = try record(id)
        // A session started without an objective keeps it empty: only a new objective must say something.
        let keeps = objective == before.objective
        guard keeps || !objective.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.invalidFields }
        guard let expected = versions[version], expected == before, expected.id == id else { throw Failure.conflict }
        _ = try runtime.history.edit(id: id, patch: HistoryPatch(objective: keeps ? nil : objective, note: note, kind: kind), expected: before)
        versions.removeValue(forKey: version)
        return try read(id: id)
    }
    /// Records past work like «Registrar trabajo…». Retrying with the same id is idempotent.
    public func register(id: String, start: String, end: String, kind: String, objective: String) throws -> Snapshot {
        guard UUID(uuidString: id) != nil, let a = Self.milliseconds(start), let b = Self.milliseconds(end), b > a
        else { throw Failure.invalidFields }
        do {
            _ = try runtime.history.register(ManualWork(id: id, start: start, end: end, kind: kind, objective: objective, elapsedMs: b - a))
        } catch ManualWorkFailure.invalid { throw Failure.invalidFields }
        catch ManualWorkFailure.overlap { throw Failure.overlap }
        catch ManualWorkFailure.conflict { throw Failure.conflict }
        return try read(id: id)
    }
    private static func milliseconds(_ stamp: String) -> Double? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return (precise.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)).map { $0.timeIntervalSince1970 * 1000 }
    }
    /// Preserve the existing Calendar event when exactly one conflict exists for this record.
    public func keepCalendar(id: String, version: String) throws -> Snapshot {
        runtime.settleNow()
        let before = try record(id)
        guard let expected = versions[version], expected == before, expected.id == id else { throw Failure.conflict }
        let conflicts = runtime.calendar.syncConflicts.filter { $0.sessionID == id && !$0.deleting }
        guard conflicts.count == 1, let conflict = conflicts.first, conflict.event != nil else { throw Failure.unavailable }
        try runtime.calendar.resolveSyncConflict(conflict, keepCalendar: true)
        versions.removeValue(forKey: version)
        try runtime.replay()
        return try read(id: id)
    }
}
