import Foundation

/// A durable, coalescable mutation queued for Google Calendar.
/// Persisted atomically (0600) in `google-calendar-outbox.json` so offline edits and mid-flight
/// process restarts never lose user changes or create duplicates.
struct GoogleOutboxOp: Codable, Equatable {
    enum Kind: String, Codable, Equatable {
        case create
        case patch
        case delete
        case saveSeries
        case deleteSeries
    }

    var opID: String
    var kind: Kind
    var calendarID: String
    var eventID: String
    var generation: Int
    var event: CalendarEvent
    var expected: CalendarEvent?
    var expectedEtag: String?
    var scope: String? // CalendarScope.rawValue for series operations
    var attempts: Int = 0
    var nextRetryAt: Date?
    var createdAt: Date
    /// The steps it answers for (`CalendarAsker`), "" for Ángel's own gesture; folded changes keep them all.
    var steps: [String]?
    /// Google said no to it and nobody has been told yet: kept beside the queue, never sent again.
    var refused: String?
    /// He agreed to write to its guests. nil: queued by a version that did not ask, and goes out as it did.
    var tells: Bool?
    /// Where the whole series started when this change of it was about to leave for the first time: tried again, it aims at the same hours.
    var seriesStart: String?
    /// The one it brings back (`CalendarAsker.instead`): it waits behind its removal, and does not go if Google kept it.
    var instead: String?
    /// Refused, a removal: the copies that were not made because of it.
    var copies: [String]?
}

/// Thread-safe, crash-durable persistent outbox with coalescing rules:
/// - queued create + patch  → fold into single create (1 HTTP POST instead of 2)
/// - queued create + delete → cancel both (0 HTTP!)
/// - queued patch  + patch  → fold into single patch (5 rapid nudges → 1 PATCH)
/// - queued patch  + delete → collapse into delete (1 HTTP DELETE instead of 2)
final class GoogleCalendarOutbox {
    let file: URL?
    private let lock = NSLock()
    private var ops: [GoogleOutboxOp] = []
    private var inFlight: GoogleOutboxOp?
    private var refused: [GoogleOutboxOp] = []
    private var generationCounter = 0
    /// Copies taken away again before they left → the one they brought back.
    private var twins: [String: String] = [:]
    /// What was waiting could not be read on opening; what is waiting cannot be written now.
    private var damaged: String?, unsaved: String?
    /// What he has to know of this file: with it wrong, a change shown as done may not get to Google.
    var problem: String? { lock.withLock { unsaved ?? damaged } }
    /// The checks do not wait between tries.
    var haste = 1.0

    init(directory: URL?) {
        self.file = directory.map { $0.appendingPathComponent("google-calendar-outbox.json") }
        load()
    }

    private func load() {
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        guard let data = try? Data(contentsOf: file), let decoded = try? JSONDecoder().decode([GoogleOutboxOp].self, from: data) else {
            // Unreadable: set aside, never replaced by the next change.
            damaged = "no se han podido leer los cambios que faltaban por subir; comprueba en Google los últimos que hiciste"
            try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("ilegible-\(Int(Date().timeIntervalSince1970)).json"))
            return
        }
        // Any of them may have left before the app died: nothing here knows whether Google has it.
        refused = decoded.filter { $0.refused != nil }
        var ahead = Set<String>()
        ops = decoded.filter { $0.refused == nil }.map { var op = $0
            // One that waits behind a removal has not left.
            if op.instead.map(ahead.contains) != true { op.attempts = max(1, op.attempts) }
            ahead.insert(op.eventID); return op
        }
        generationCounter = decoded.map(\.generation).max() ?? 0
    }

    private func persistLocked() {
        guard let file else { return }
        let all = refused + (inFlight.map { [$0] } ?? []) + ops
        // Only this way out leaves it as good.
        unsaved = "no se puede guardar en el disco lo que cambias; no cierres la app hasta que esté en Google"
        if all.isEmpty {
            try? FileManager.default.removeItem(at: file)
            if !FileManager.default.fileExists(atPath: file.path) { unsaved = nil }
            return
        }
        guard let data = try? JSONEncoder().encode(all) else { return }
        let manager = FileManager.default
        try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = file.deletingLastPathComponent().appendingPathComponent("." + file.lastPathComponent + ".tmp")
        guard manager.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(tmp.path, file.path) != 0 { try? manager.removeItem(at: tmp) } else { unsaved = nil }
    }

    func nextGeneration() -> Int {
        lock.withLock { generationCounter += 1; return generationCounter }
    }

    var isEmpty: Bool { lock.withLock { ops.isEmpty && inFlight == nil } }
    var count: Int { lock.withLock { ops.count + (inFlight == nil ? 0 : 1) } }
    func snapshotAll() -> [GoogleOutboxOp] { lock.withLock { (inFlight.map { [$0] } ?? []) + ops } }

    enum EnqueueOutcome: Equatable {
        case queued(GoogleOutboxOp)
        case coalesced(GoogleOutboxOp, replacedOpID: String)
        case cancelled(cancelledOpID: String)
    }

    /// Enqueues `op` and coalesces it against any not-yet-in-flight operation targeting the same event.
    @discardableResult
    func enqueue(_ raw: GoogleOutboxOp) -> EnqueueOutcome {
        lock.withLock {
            var op = raw
            if op.generation == 0 { generationCounter += 1; op.generation = generationCounter }
            if let instead = op.instead, let first = twins[instead] { op.instead = first }
            // Changed since it was brought back, whatever it is that changed: that is only in this one, and it is made.
            if op.kind != .delete { for index in ops.indices where ops[index].kind == .create && ops[index].eventID == op.eventID { ops[index].instead = nil } }
            // Only over one that never left: Google may already have the other, with its answer lost, and folding this into it would change or remove
            // something it does not know was made.
            if let idx = ops.lastIndex(where: { $0.eventID == op.eventID && $0.kind != .saveSeries && $0.kind != .deleteSeries }), ops[idx].attempts == 0 {
                let prev = ops[idx], both = (prev.steps ?? []) + (op.steps ?? []).filter { prev.steps?.contains($0) != true }
                switch (prev.kind, op.kind) {
                case (.create, .patch) where prev.calendarID == op.event.calendarID:
                    var merged = prev
                    merged.event = op.event
                    if merged.tells == false { merged.tells = op.tells }
                    merged.generation = op.generation; merged.steps = both
                    ops[idx] = merged
                    persistLocked()
                    return .coalesced(merged, replacedOpID: prev.opID)
                case (.create, .delete):
                    ops.remove(at: idx)
                    if let instead = prev.instead { twins[prev.eventID] = instead }
                    persistLocked()
                    return .cancelled(cancelledOpID: prev.opID)
                case (.patch, .patch):
                    var merged = prev
                    merged.event = op.event
                    if merged.tells == false { merged.tells = op.tells }
                    merged.generation = op.generation; merged.steps = both
                    ops[idx] = merged
                    persistLocked()
                    return .coalesced(merged, replacedOpID: prev.opID)
                case (.patch, .delete):
                    var replacement = op
                    replacement.steps = both
                    replacement.expected = prev.expected ?? op.expected
                    replacement.expectedEtag = prev.expectedEtag ?? op.expectedEtag
                    ops[idx] = replacement
                    persistLocked()
                    return .coalesced(replacement, replacedOpID: prev.opID)
                default:
                    ops.append(op)
                    persistLocked()
                    return .queued(op)
                }
            }
            ops.append(op)
            persistLocked()
            return .queued(op)
        }
    }

    /// Claims the next ready operation (respecting `nextRetryAt` backoff).
    func claimNext(now: Date) -> GoogleOutboxOp? {
        lock.withLock {
            guard inFlight == nil, let index = readyLocked(now) else { return nil }
            let op = ops.remove(at: index)
            inFlight = op
            return op
        }
    }
    /// How long until something can go: nothing at all, if it can already.
    func wait(now: Date) -> TimeInterval? {
        lock.withLock { readyLocked(now) != nil ? 0 : ops.compactMap(\.nextRetryAt).min().map { max(0.01, $0.timeIntervalSince(now)) } }
    }
    private func readyLocked(_ now: Date) -> Int? {
        // A change waits behind an earlier one of the same event, one of a series behind any of its days, and one of its days behind the series.
        var events = Set<String>(), series = Set<String>(), days = Set<String>()
        return ops.firstIndex(where: { op in
            let whole = op.kind == .saveSeries || op.kind == .deleteSeries, of = op.expected?.seriesID ?? op.event.seriesID
            let behind = events.contains(op.eventID) || op.instead.map(events.contains) == true || series.contains(of) || whole && days.contains(of)
            if op.nextRetryAt.map({ $0 <= now }) ?? true, !behind { return true }
            events.insert(op.eventID)
            if !of.isEmpty { if whole { series.insert(of) } else { days.insert(of) } }
            return false
        })
    }

    /// On disk before the request leaves.
    func aim(_ opID: String, from start: Date) {
        lock.withLock {
            guard inFlight?.opID == opID, inFlight?.seriesStart == nil else { return }
            inFlight!.seriesStart = CalendarDates.text(start); persistLocked()
        }
    }

    /// `tag`: the version Google gave it. The changes of the same event that wait behind come after it, also if the app dies now.
    func completeInFlight(_ opID: String, tag: String? = nil) {
        lock.withLock {
            if let tag, let done = inFlight, done.opID == opID {
                for index in ops.indices where ops[index].eventID == done.eventID && ops[index].expectedEtag == done.expectedEtag { ops[index].expectedEtag = tag }
            }
            if inFlight?.opID == opID { inFlight = nil }
            persistLocked()
        }
    }

    /// Out of the queue and kept as refused in the same write to disk: closing the app now cannot lose either.
    /// Returns what goes with it: a removal refused leaves the event there, so the copy that was to bring it back is not made.
    @discardableResult func refuseInFlight(_ opID: String, reason: String) -> [GoogleOutboxOp] {
        lock.withLock {
            guard var op = inFlight, op.opID == opID else { return [] }
            var spared: [GoogleOutboxOp] = []
            if op.kind == .delete {
                // As Google has it: a change folded into the removal did not get there, and the copy has it.
                let there = op.expected ?? op.event
                func same(_ copy: CalendarEvent) -> Bool {
                    copy.title == there.title && copy.notes == there.notes && copy.location == there.location && copy.colorID == there.colorID
                        && copy.calendarID == there.calendarID && CalendarDates.same(copy.start, there.start) && CalendarDates.same(copy.end, there.end)
                }
                spared = ops.filter { $0.instead == op.eventID && $0.attempts == 0 && same($0.event) }
                ops.removeAll { copy in spared.contains { $0.opID == copy.opID } }
                if !spared.isEmpty { op.copies = spared.map(\.eventID) }
            }
            op.refused = reason; refused.append(op); inFlight = nil
            persistLocked()
            return spared
        }
    }
    /// The refused ones nobody has been told of. One of an order with more changes on their way waits for them: it is taken back whole.
    var untold: [GoogleOutboxOp] {
        lock.withLock {
            let waiting = Set(((inFlight.map { [$0] } ?? []) + ops).flatMap { $0.steps ?? [] }.map(CalendarAsker.order)).subtracting([""])
            return refused.filter { waiting.isDisjoint(with: ($0.steps ?? []).map(CalendarAsker.order)) }
        }
    }
    /// All of them, told or waiting to be.
    var allRefused: [GoogleOutboxOp] { lock.withLock { refused } }
    /// Who is still to be told of a refusal; nobody: forgotten.
    func keepRefusal(_ opID: String, for steps: [String]) {
        lock.withLock {
            guard let index = refused.firstIndex(where: { $0.opID == opID }) else { return }
            if steps.isEmpty { refused.remove(at: index) } else { refused[index].steps = steps }
            persistLocked()
        }
    }

    /// Tried with no session: what these wait for is not time but signing in again.
    private var signedOut = Set<String>()
    func waitForSession(_ opID: String) { lock.withLock { _ = signedOut.insert(opID) } }
    func signedIn() {
        lock.withLock {
            guard !signedOut.isEmpty else { return }
            for index in ops.indices where signedOut.contains(ops[index].opID) { ops[index].nextRetryAt = nil }
            signedOut = []; persistLocked()
        }
    }

    /// Re-queues the in-flight operation for retry (offline, 429, 5xx) with exponential backoff + jitter.
    func requeueInFlight(_ opID: String, retryAfter: TimeInterval?, now: Date, jitter: Double? = nil) -> GoogleOutboxOp? {
        lock.withLock {
            guard var op = inFlight, op.opID == opID else { return nil }
            op.attempts += 1
            let base = min(60.0, 0.25 * pow(2.0, Double(max(0, op.attempts - 1))))
            let factor = jitter ?? Double.random(in: 0.8...1.2)
            let delay = retryAfter ?? base * factor * haste
            op.nextRetryAt = now.addingTimeInterval(delay)
            inFlight = nil
            ops.insert(op, at: 0)
            persistLocked()
            return op
        }
    }

    /// What waits to be sent; a refusal not told yet stays.
    func clear() {
        lock.withLock {
            ops.removeAll(); inFlight = nil
            persistLocked()
        }
    }

    /// Overlays pending durable operations onto a calendar's materialized events so restarts/polls
    /// never hide or revert un-synced user edits while they wait to reach Google.
    func overlay(_ events: [CalendarEvent], calendarID: String) -> [CalendarEvent] {
        let all = snapshotAll()
        guard !all.isEmpty else { return events }
        var result = events
        for op in all {
            switch op.kind {
            case .create:
                guard op.event.calendarID == calendarID else { continue }
                result.removeAll { $0.eventID == op.eventID }
                result.append(op.event)
            case .patch:
                if op.calendarID == calendarID && op.event.calendarID != calendarID {
                    result.removeAll { $0.eventID == op.eventID }
                } else if op.event.calendarID == calendarID {
                    result.removeAll { $0.eventID == op.eventID }
                    result.append(op.event)
                }
            case .delete:
                if op.calendarID == calendarID {
                    result.removeAll { $0.eventID == op.eventID }
                }
            case .saveSeries:
                if op.calendarID == calendarID && op.event.calendarID != calendarID {
                    result.removeAll { $0.eventID == op.eventID }
                } else if op.event.calendarID == calendarID {
                    result.removeAll { $0.eventID == op.eventID }
                    result.append(op.event)
                }
            case .deleteSeries:
                if op.calendarID == calendarID {
                    if op.scope == CalendarScope.all.rawValue {
                        result.removeAll { $0.seriesID == op.event.seriesID }
                    } else if let cutStart = CalendarDates.parse(op.event.originalStart.isEmpty ? op.event.start : op.event.originalStart) {
                        result.removeAll { ev in
                            ev.seriesID == op.event.seriesID
                                && (CalendarDates.parse(ev.originalStart.isEmpty ? ev.start : ev.originalStart).map { $0 >= cutStart } ?? false)
                        }
                    }
                }
            }
        }
        return result
    }
}
