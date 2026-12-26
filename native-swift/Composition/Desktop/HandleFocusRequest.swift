import Foundation
import Sessions
import NativeApp

/// A task as the local control channel names it: the organizer's local id plus where it lives (Notion page, Todoist).
struct FocusTask: Encodable, Equatable {
    let id: String, title: String, project: String, origin: String
    /// Notion workspace of the page (nil for Todoist).
    let workspace: String?
    let originID: String, url: String
    let estimateMinutes: Int?
    /// Planned for today or overdue.
    let today: Bool
}

/// The open session (if any) and the last one that ended, so a client can tell when a session finished.
struct FocusStatus: Encodable {
    struct Active: Encodable {
        let id: String, phase: String, kind: String, mode: String, objective: String, startedAt: String
        let targetMs: Double, elapsedMs: Double, remainingMs: Double
        /// Past its target the timer keeps counting as a stopwatch: the original target (nil before that).
        let overtimeFromMs: Double?
        let task: FocusTask?
        let blockTasks: [FocusTask]
    }
    let active: Active?
    let lastFinished: FocusSession?
    /// Starts go through the organizer (a calendar block from now and task time); false: plain sessions.
    let organizer: Bool
}

/// The result of reading every task origin again on request (`focus_sync`), as the sync detail shows it.
struct FocusSync: Encodable {
    /// One configured origin: `ok`, `error` (with the reason the detail shows) or `off` (with why).
    struct Origin: Encodable, Equatable { let name: String, status: String; let note: String? }
    /// When this read finished.
    let syncedAt: String
    /// Open tasks after it, from every origin.
    let tasks: Int
    let origins: [Origin]
    /// The local task register could not be read or saved (nil when fine).
    let localError: String?
}

/// A closed (or open) session for summaries and reports. `elapsedMs` is focus time without pauses.
struct FocusSession: Encodable {
    /// A stretch of focus between pauses (end nil while it runs). Activity outside these is not this session's.
    struct Segment: Encodable { let start: String, end: String? }
    let id: String, objective: String, kind: String, startedAt: String
    let endedAt: String?
    let elapsedMs: Double
    let note: String
    let tasks: [FocusTask]
    let segments: [Segment]
}

/// What the control channel needs from the organizer. Composition connects `DesktopOrganizer`.
@MainActor protocol FocusControlOrganizer: AnyObject {
    /// A block from this minute for `minutes` and its session, the task (if any) active in it. Throws when nothing started.
    func controlStart(minutes: Int, objective: String, kind: String, taskIDs: [String]) throws
    func controlTasks() -> [FocusTask]
    /// Reads every origin again now, as «Reintentar» does, after any read already under way.
    func controlSync() async -> FocusSync
    func controlTask(id: String) -> FocusTask?
    /// The tasks a session worked on: the one it started from and every task it switched to, in order.
    func controlSessionTasks(_ sessionID: String) -> [FocusTask]
    /// The task the session is on now (its last switch, else the task it started from).
    func controlCurrentTask(_ sessionID: String) -> FocusTask?
    /// All tasks in the running block, including those that have not received any time yet.
    func controlBlockTasks() -> [FocusTask]
}

enum FocusControlFailure: Error { case busy, unknownTask }

extension LocalHistoryMailbox {
    static let focusOperations: Set<String> = ["focus_status", "focus_start", "focus_start_block", "focus_pause", "focus_resume", "focus_finish",
                                               "focus_tasks", "sessions"]

    /// `focus_sync` answers once the origins have been read again: it runs after the request is claimed.
    func handleSyncRequest(_ request: Request) async -> Response {
        guard request.token == token else { return Response(ok: false, error: "unauthorized", record: nil) }
        guard let organizer = focusOrganizer else { return Response(ok: false, error: "no_organizer", record: nil) }
        return Response(ok: true, error: nil, record: nil, sync: await organizer.controlSync())
    }

    /// Focus operations; nil for any other operation (history requests keep their own handler).
    func handleFocusRequest(_ request: Request) -> Response? {
        guard Self.focusOperations.contains(request.operation) else { return nil }
        let commands = runtime.commands
        do {
            switch request.operation {
            case "focus_status": break
            case "focus_tasks": return Response(ok: true, error: nil, record: nil, tasks: focusOrganizer?.controlTasks() ?? [])
            case "sessions": return try listSessions(request)
            case "focus_start", "focus_start_block": return try startFocus(request)
            case "focus_pause", "focus_resume", "focus_finish":
                let active = runtime.sessions.snapshot().active
                // A client that names the session it shows never acts on a different one started meanwhile.
                if let id = request.id, active?.id != id { return failure("stale_session") }
                switch (request.operation, active?.phase) {
                case ("focus_pause", "running"?): try commands.pause()
                case ("focus_resume", "paused"?): try commands.resume()
                case ("focus_finish", let phase?) where phase != "finished": try commands.finish()
                default: return failure("invalid_state")
                }
            default: return failure("unknown_operation")
            }
            return Response(ok: true, error: nil, record: nil, focus: focusStatus())
        } catch {
            onDiagnostic(request.operation, (error as NSError).code)
            return failure("failed")
        }
    }

    private func failure(_ code: String, _ warning: String? = nil) -> Response {
        Response(ok: false, error: code, record: nil, focus: focusStatus(), warning: warning)
    }

    private func startFocus(_ request: Request) throws -> Response {
        let objective = (request.objective ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = request.kind ?? "deep"
        guard let minutes = request.minutes, (1...480).contains(minutes), objective.count <= 180,
              ["deep", "shallow"].contains(kind) else { return failure("invalid_fields") }
        guard runtime.sessions.snapshot().active == nil else { return failure("busy") }
        var seen = Set<String>()
        let ids = ((request.tasks ?? []) + (request.task.map { [$0] } ?? [])).filter { seen.insert($0).inserted }
        guard ids.count <= 30, !ids.isEmpty || (request.operation == "focus_start" && request.tasks == nil) else {
            return failure("invalid_fields")
        }
        guard ids.isEmpty || focusOrganizer != nil else { return failure("unknown_task") }
        let title = objective.isEmpty && ids.isEmpty ? "Deep work" : objective
        var warning: String?
        if let organizer = focusOrganizer {
            do { try organizer.controlStart(minutes: minutes, objective: title, kind: kind, taskIDs: ids) }
            catch FocusControlFailure.busy { return failure("busy") }
            catch FocusControlFailure.unknownTask { return failure("unknown_task") }
            catch {
                // Only a free timer can run without a block.
                onDiagnostic("focus_block", (error as NSError).code)
                if !ids.isEmpty { return failure("calendar_block_failed") }
                warning = "calendar_block_failed"
            }
        } else { warning = "no_organizer" }
        if runtime.sessions.snapshot().active == nil {
            guard ids.isEmpty else { return failure("failed") }
            try runtime.commands.configure(SessionConfiguration(minutes: minutes, mode: "timer", kind: kind))
            try runtime.commands.start(objective: title)
        }
        guard runtime.sessions.snapshot().active != nil else { return failure("failed") }
        return Response(ok: true, error: nil, record: nil, focus: focusStatus(), warning: warning)
    }

    private func listSessions(_ request: Request) throws -> Response {
        guard let from = request.from.flatMap(Self.date), let to = request.to.flatMap(Self.date), from < to,
              to.timeIntervalSince(from) <= 62 * 86400 else { return failure("invalid_fields") }
        let snapshot = runtime.sessions.snapshot()
        var records = runtime.sessions.records()
        if let active = snapshot.active, !records.contains(where: { $0.id == active.id }) { records.append(active) }
        let listed = records.filter { record in
            guard let start = Self.date(record.startedAt) else { return false }
            return start >= from && start < to
        }.sorted { $0.startedAt < $1.startedAt }.prefix(200)
        return Response(ok: true, error: nil, record: nil, sessions: listed.map { record in
            let open = snapshot.active?.id == record.id
            return session(record, elapsedMs: open ? snapshot.elapsedMs : record.elapsedMs)
        })
    }

    func focusStatus() -> FocusStatus {
        let snapshot = runtime.sessions.snapshot()
        let active = snapshot.active.flatMap { record -> FocusStatus.Active? in
            guard record.phase != "finished" else { return nil }
            return FocusStatus.Active(id: record.id, phase: record.phase, kind: record.kind, mode: record.mode,
                objective: record.objective, startedAt: record.startedAt, targetMs: record.targetMs,
                elapsedMs: snapshot.elapsedMs, remainingMs: snapshot.remainingMs, overtimeFromMs: record.overtimeFromMs,
                task: focusOrganizer?.controlCurrentTask(record.id), blockTasks: focusOrganizer?.controlBlockTasks() ?? [])
        }
        let last = runtime.sessions.records().filter { $0.phase == "finished" && $0.endedAt != nil }
            .max { ($0.endedAt ?? "") < ($1.endedAt ?? "") }
        return FocusStatus(active: active, lastFinished: last.map { session($0, elapsedMs: $0.elapsedMs) },
                           organizer: focusOrganizer != nil)
    }

    private func session(_ record: SessionRecord, elapsedMs: Double) -> FocusSession {
        FocusSession(id: record.id, objective: record.objective, kind: record.kind, startedAt: record.startedAt,
                     endedAt: record.endedAt, elapsedMs: elapsedMs, note: record.result ?? "",
                     tasks: focusOrganizer?.controlSessionTasks(record.id) ?? [],
                     segments: (record.segments ?? []).filter { $0.removed != true }.map { FocusSession.Segment(start: $0.start, end: $0.end) })
    }

    static func date(_ stamp: String) -> Date? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
    }
}
