import Foundation

/// Applies confirmed units with the write contract of docs/ORGANIZER-VERIFICATION.md: read right before writing,
/// never overwrite a field changed since confirmation, retry only network/5xx/429 with the same operation id,
/// read back after writing, undo in reverse order under the version condition. One unit or source failing never
/// stops the others. Every state change is persisted before the next request. Between two waits it runs where its caller does: several
/// tasks may use it at once if all of them are of one actor and no two of them have to do with the same source (`lanes`).
public final class TaskSyncEngine {
    public let store: TaskStore
    public private(set) var sourceErrors: [String: String] = [:]
    /// Last failure to write the ledger; while set, no request is sent.
    public private(set) var persistError: String?
    let sources: [TaskSource]
    let now: () -> Date
    let calendar: Calendar
    let sleep: (TimeInterval) async -> Void
    let maxAttempts = 3
    let baseDelay: TimeInterval = 1
    /// Adapters time requests out at 30 s; an uncertain request is looked up after that plus 2 min.
    static let uncertainWindow: TimeInterval = 30 + 120

    public init(store: TaskStore, sources: [TaskSource], now: @escaping () -> Date = Date.init, calendar: Calendar = .current,
                sleep: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) {
        self.store = store; self.sources = sources; self.now = now; self.calendar = calendar; self.sleep = sleep
    }

    public var units: [TaskWriteUnit] { store.units }
    public var pending: [TaskWriteUnit] { store.units.filter { $0.status.isPending } }
    public func status(of unitID: String) -> TaskUnitStatus? { store.units.first { $0.id == unitID }?.status }

    // MARK: Reading

    /// The sources that have never answered, in this launch or before; an empty list is really empty when there is none.
    public var unread: [String] { sources.map(\.cursorKey).filter { store.cursors[$0] == nil } }

    /// The description of `item`: the synced one, or else its source's on-demand read (Notion page body). Touches no
    /// store state, so it may run beside a sync; a failure reads as no description.
    public func notes(for item: TaskItem) async -> String? {
        if let notes = item.notes { return notes }
        guard let source = source(for: item.origin) else { return nil }
        return (try? await source.notes(item.origin, originID: item.originID)) ?? nil
    }

    // MARK: A queue for each source

    public var lanes: [String] { sources.map(\.cursorKey) }
    public func lane(of origin: TaskOrigin) -> String? { source(for: origin)?.cursorKey }
    /// The sources a unit has to do with; one whose task is not known by now asks nothing of any.
    private func lanes(of unit: TaskWriteUnit) -> Set<String> {
        Set(unit.writes.flatMap { [writeOrigin($0) ?? target($0)?.origin ?? $0.sentFrom?.origin, $0.destination, $0.destination == nil ? nil : $0.sentFrom?.origin] }.compactMap { $0.flatMap(lane) })
    }
    private func within(_ unit: TaskWriteUnit, _ lanes: Set<String>?) -> Bool { lanes.map { self.lanes(of: unit).isSubset(of: $0) } ?? true }
    /// What there is at this moment, for whoever draws it on another thread. The newest has the highest number.
    public struct Photo {
        public let number: Int, items: [TaskItem], units: [TaskWriteUnit], unread: [String], blank: Bool, sourceErrors: [String: String], persistError: String?
    }
    public func photo() -> Photo {
        store.photos += 1
        return Photo(number: store.photos, items: store.items, units: store.units, unread: unread, blank: store.cursors.isEmpty, sourceErrors: sourceErrors, persistError: persistError)
    }

    /// Incremental pull of every source, or of `lane` alone, then reconciliation of uncertain creates and pending undos.
    public nonisolated(nonsending) func refresh(only lane: String? = nil) async {
        for source in sources where lane == nil || source.cursorKey == lane {
            do {
                let pull = try await source.pull(cursor: store.cursors[source.cursorKey])
                for item in pull.items { store.merge(item) }
                var removed = Set(pull.removed)
                if pull.replacesAll {
                    let present = Set(pull.items.map(\.originID))
                    removed.formUnion(store.items.filter { source.handles($0.origin) && !present.contains($0.originID) }.map(\.originID))
                }
                store.remove(originIDs: removed, where: source.handles)
                store.resolveParents()
                store.cursors[source.cursorKey] = pull.cursor
                sourceErrors[source.cursorKey] = nil
                persist()
            } catch {
                sourceErrors[source.cursorKey] = (error as? TaskSourceError)?.reason ?? "no se pudo leer"
            }
        }
        let lanes = lane.map { Set([$0]) }
        await reconcileUncertain(in: lanes)
        await resumeUndos(in: lanes)
    }

    // MARK: Writing

    /// Records the units (operation ids and confirmed values) before sending anything, then applies them in
    /// dependency order. Returns the stored units after this pass.
    @discardableResult
    public nonisolated(nonsending) func confirm(units: [TaskWriteUnit]) async -> [TaskWriteUnit] {
        record(units)
        // What waits before them on the same field goes first: after them, it would undo them.
        let behind = Set(units.flatMap { unit in store.units.first { $0.id == unit.id }?.writes.flatMap { $0.behind ?? [] } ?? [] })
        let ahead = store.units.filter { $0.status.isPending && $0.writes.contains { $0.undo == nil && behind.contains($0.operationID) } }.map(\.id)
        for id in ordered(ahead + units.map(\.id)) { await process(unitID: id) }
        return units.compactMap { unit in store.units.first { $0.id == unit.id } }
    }

    /// The first half of `confirm`: on disk and nothing sent. What is recorded goes out with `confirm` or `resume`.
    public func record(_ units: [TaskWriteUnit]) {
        for var unit in units where !store.units.contains(where: { $0.id == unit.id }) {
            unit.confirmedAt = now()
            // A task made here and not there yet: whatever is said of it goes behind it.
            for write in unit.writes where !write.isCreate && store.item(id: write.taskID) == nil {
                let maker = store.units.last { $0.status.isPending && $0.writes.contains { $0.isCreate && $0.taskID == write.taskID && $0.undo == nil } }
                if let maker, !unit.dependsOn.contains(maker.id) { unit.dependsOn.append(maker.id) }
            }
            for index in unit.writes.indices where !unit.writes[index].isCreate {
                if let item = store.item(id: unit.writes[index].taskID) {
                    unit.writes[index].before = observed(unit.writes[index].change, item)
                } else if let made = beingMade(unit.writes[index].taskID, among: unit.dependsOn) {
                    unit.writes[index].before = observed(unit.writes[index].change, made)
                } else {
                    unit.writes[index].state = .failed("unknown task")
                }
                let write = unit.writes[index], item = store.item(id: write.taskID)
                if write.change == .complete, item?.repeats != nil { unit.writes[index].asked = item?.due }
                let ahead = store.units.filter(\.status.isPending).flatMap(\.writes).filter { $0.taskID == write.taskID && $0.state == .pending && $0.undo == nil && ($0.isCreate || crosses($0) || moves($0.change, item, field(write.change, item))) }
                if !ahead.isEmpty { unit.writes[index].behind = ahead.map(\.operationID) }
            }
            store.units.append(unit)
        }
        persist()
    }
    /// A task whose creation still waits to go, as it will be: what is said of it meanwhile (its priority, how long)
    /// goes behind. The state Notion gives a new page is not known until it is made: `leftByEarlier` takes it for its own.
    private func beingMade(_ id: String, among units: [String]) -> TaskItem? {
        store.units.filter { units.contains($0.id) && $0.status.isPending }.flatMap(\.writes).lazy.compactMap { write -> TaskItem? in
            guard write.taskID == id, case let .create(title, due, origin, _, _, _, repeats) = write.change else { return nil }
            var item = TaskItem(id: id, origin: origin, originID: "", title: title, due: due, version: ""); item.repeats = repeats; return item
        }.first
    }
    /// Takes back a unit nothing was sent of, at once and on disk; nil: some of it may have left, use `undo`.
    public func withdraw(unitID: String) -> TaskWriteUnit? {
        guard let unit = index(of: unitID), store.units[unit].writes.allSatisfy({ $0.state == .pending && $0.sentAt == nil }) else { return nil }
        for index in store.units[unit].writes.indices { store.units[unit].writes[index].state = .cancelled }
        persist()
        return store.units[unit]
    }

    /// Sends what is still pending (after a restart or a lost connection) and pending undos.
    @discardableResult
    public nonisolated(nonsending) func resume(in lanes: Set<String>? = nil) async -> [TaskWriteUnit] {
        for id in ordered(store.units.filter { $0.status.isPending && within($0, lanes) }.map(\.id)) { await process(unitID: id) }
        await resumeUndos(in: lanes)
        return pending
    }

    func ordered(_ ids: [String]) -> [String] {
        var result: [String] = []
        func visit(_ id: String, _ path: Set<String>) {
            guard !result.contains(id), !path.contains(id), let unit = store.units.first(where: { $0.id == id }) else { return }
            for dependency in unit.dependsOn where ids.contains(dependency) { visit(dependency, path.union([id])) }
            result.append(id)
        }
        for id in ids { visit(id, []) }
        return result
    }

    nonisolated(nonsending) func process(unitID: String) async {
        guard let unitIndex = index(of: unitID) else { return }
        let unit = store.units[unitIndex]
        // What it hung from was never made: neither is this.
        if unit.dependsOn.contains(where: { dependency in [.failed, .expired, .undone].contains(store.units.first { $0.id == dependency }?.status) }) {
            for index in unit.writes.indices where unit.writes[index].state == .pending { store.units[unitIndex].writes[index].state = .cancelled }
            store.units[unitIndex].waitingOn = []; persist(); return
        }
        let waiting = unit.dependsOn.filter { dependency in store.units.first { $0.id == dependency }?.status != .applied }
        store.units[unitIndex].waitingOn = waiting
        persist()
        guard waiting.isEmpty, unit.writes.allSatisfy({ $0.undo == nil }) else { return }
        let behind = Set(unit.writes.flatMap { $0.behind ?? [] })
        guard behind.isEmpty || !store.units.contains(where: { $0.id != unitID && $0.status.isPending && $0.writes.contains { $0.state == .pending && behind.contains($0.operationID) } }) else { return }

        // Pre-check everything the unit touches; if any write cannot go, nothing of the unit is sent.
        var pendingIndices = unit.writes.indices.filter { unit.writes[$0].state == .pending }
        guard unit.writes.allSatisfy({ $0.state == .pending || $0.state == .applied }) else { return }
        var stopped = false, lastChecked: Int?
        // One whose copy is already made in its new origin only has to be finished.
        for index in pendingIndices where !unit.writes[index].isCreate && !(crosses(unit.writes[index]) && unit.writes[index].originID != nil) {
            switch await check(unitID: unitID, index: index) {
            case .send: break
            case .done: pendingIndices.removeAll { $0 == index }
            case .stop: stopped = true
            }
            lastChecked = index
        }
        if stopped { persist(); return }

        // Every write is read again right before it leaves, except one whose pre-check was the last request.
        for (position, index) in pendingIndices.enumerated() {
            let fresh = position == 0 && index == lastChecked
            guard crosses(unit.writes[index]) ? await relocate(unitID: unitID, index: index) : await send(unitID: unitID, index: index, fresh: fresh) else { return }
        }
    }

    enum Check { case send, done, stop }

    /// Reads field and version right before writing.
    nonisolated(nonsending) func check(unitID: String, index: Int) async -> Check {
        var write = store.units[self.index(of: unitID)!].writes[index]
        guard let cached = target(write), let source = source(for: cached.origin) else {
            update(unitID, index) { $0.state = .failed("unknown task") }; return .stop
        }
        let current: TaskItem?
        do { current = try await withRetries { try await source.read(cached.origin, originID: cached.originID) } }
        catch { return stop(unitID, index, error) }
        guard let current else {
            store.remove(originIDs: [cached.originID], where: { $0 == cached.origin })
            // A delete that left before and whose answer was lost: the task is gone, as Deep Work asked.
            if write.isDelete, write.sentAt != nil {
                update(unitID, index) { $0.state = .applied; $0.originID = cached.originID }; return .done
            }
            update(unitID, index) { $0.state = .failed("deleted") }; return .stop
        }
        let merged = store.merge(current, id: write.taskID)
        let value = write.change.value(of: merged)
        // Two changes of the same field made with no connection: what the first one left is not an edit from elsewhere. Nor when this one
        // had tried to leave as well: the first goes again before it.
        if write.sentAt == nil || write.behind != nil, observed(write.change, merged) != write.before, leftByEarlier(unitID, write, merged) {
            write.before = observed(write.change, merged); update(unitID, index) { $0.before = write.before }
        }
        // One that repeats is never read as done. Closed by this write (its answer was lost), or by an earlier one that was still
        // waiting when this was asked: closing it again would skip a date.
        if write.change == .complete, write.sentFrom.map({ movedOn(merged, from: $0) }) ?? (merged.repeats != nil && leftByEarlier(unitID, write, merged, closing: true)) {
            store.ownVersions[merged.id] = merged.version
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version }; return .done
        }
        if write.change == .complete, write.sentAt == nil, let asked = write.asked, merged.repeats != nil, TaskDates.isLater(merged.due, than: asked) {
            noteOutsideEdit(merged)
            update(unitID, index) { $0.state = .conflict(value) }; return .stop
        }
        if value == write.change.target {
            if write.sentAt == nil {
                noteOutsideEdit(merged)
                // Moved since confirmation with nothing sent: reached elsewhere, maybe through another state (Notion
                // «Esperando» → «Algún día»). Not Deep Work's transition, so nothing of it is undone.
                if observed(write.change, merged) != write.before { update(unitID, index) { $0.state = .conflict(value) }; return .stop }
            } else if !sentContinuously(write, merged) {
                // The answer was lost and something else moved since the send: the version is not provably ours.
                noteOutsideEdit(merged)
                update(unitID, index) { $0.state = .applied; $0.changedOutside = true }; return .done
            }
            store.ownVersions[merged.id] = merged.version
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version }; return .done
        }
        if observed(write.change, merged) != write.before { update(unitID, index) { $0.state = .conflict(value) }; return .stop }
        // A date already past goes too: it waited here past its day, or it is where he takes the task back to. Late it is seen; unsaid it would be lost.
        noteOutsideEdit(merged)
        return .send
    }

    /// An earlier change of the same field was still waiting when this one was confirmed, it left first, and nobody has touched
    /// the task since: its version is the one Deep Work left.
    /// `closing`: and that one was to complete it.
    private func leftByEarlier(_ unitID: String, _ write: TaskWrite, _ item: TaskItem, closing: Bool = false) -> Bool {
        guard store.ownVersions[item.id] == item.version, let confirmed = store.units[index(of: unitID)!].confirmedAt else { return false }
        return store.units.prefix { $0.id != unitID }.flatMap(\.writes).contains { earlier in
            // It may have left before this one was confirmed and its answer been lost, so its time of leaving says nothing; units of an earlier version do not say more.
            earlier.taskID == write.taskID && earlier.state == .applied && earlier.undo == nil && (write.behind?.contains(earlier.operationID) ?? ((earlier.sentAt ?? .distantPast) >= confirmed))
                // A task just made has what its origin gives a new one (Notion, a state): that is no edit either.
                && (closing ? earlier.change == .complete : earlier.isCreate || crossed(earlier) || moves(earlier.change, item, field(write.change, item)))
        }
    }

    /// A version Deep Work did not leave means the task was edited elsewhere since its last write: the earlier
    /// writes to it can no longer be undone, even after a later write of Deep Work moves the version again.
    func noteOutsideEdit(_ item: TaskItem) {
        guard let own = store.ownVersions[item.id], own != item.version else { return }
        for unit in store.units.indices {
            for index in store.units[unit].writes.indices {
                let write = store.units[unit].writes[index]
                // Includes writes whose undo failed or ended in conflict: a retried undo must still refuse.
                guard write.taskID == item.id, write.state == .applied, write.undo != .undone else { continue }
                store.units[unit].writes[index].changedOutside = true
            }
        }
        persist()
    }

    /// Sends one write with retries, then reads it back. Returns false when the unit must stop here.
    nonisolated(nonsending) func send(unitID: String, index: Int, fresh: Bool = false) async -> Bool {
        var attempt = 0
        while true {
            attempt += 1
            if attempt > 1 || !fresh, !store.units[self.index(of: unitID)!].writes[index].isCreate {
                switch await check(unitID: unitID, index: index) {
                case .send: break
                case .done: return true
                case .stop: return false
                }
            }
            let write = store.units[self.index(of: unitID)!].writes[index]
            guard let request = sourceWrite(write), let source = source(for: request.origin) else {
                update(unitID, index) { $0.state = .failed("unknown task or parent") }; return false
            }
            // A create that left in an earlier pass (the app quit before its answer was stored) may exist: only an
            // origin that ignores a second copy gets it again; otherwise it is looked up by its operation id.
            if attempt == 1, write.isCreate, write.sentAt != nil, !source.idempotentCreates {
                update(unitID, index) { $0.state = .uncertain }; return false
            }
            let gone = write.isDelete && write.sentWith == nil ? await under(write.taskID, source) : write.sentWith
            update(unitID, index) {
                if $0.sentAt == nil { $0.sentAt = self.now() }
                if !$0.isCreate { $0.sentFrom = request.current }
                $0.sentWith = gone
            }
            // The operation id must be on disk before the request leaves; nothing leaves if it is not.
            guard persistError == nil else {
                if write.sentAt == nil { store.units[self.index(of: unitID)!].writes[index].sentAt = nil }
                return false
            }
            do {
                let createdID = try await source.apply(request)
                await readBack(unitID: unitID, index: index, source: source, request: request, createdID: createdID)
                return store.units[self.index(of: unitID)!].writes[index].state == .applied
            } catch let error as TaskSourceError {
                switch error {
                case .network, .unsent, .retryable:
                    // Never taken by its origin: it is as if it had not been sent, also in the next pass.
                    let never = switch error { case .unsent, .retryable(429, _): write.sentAt == nil; default: false }
                    update(unitID, index) { $0.lastError = String(describing: error); if never { $0.sentAt = nil } }
                    guard attempt < maxAttempts, let wait = delay(attempt, error) else { return false }
                    await sleep(wait)
                case let .rejected(status, message):
                    update(unitID, index) { $0.state = .failed("\(status) \(message)") }; return false
                case .uncertain:
                    update(unitID, index) { $0.state = .uncertain; $0.lastError = String(describing: error) }; return false
                }
            } catch {
                update(unitID, index) { $0.state = .failed(String(describing: error)) }; return false
            }
        }
    }

    /// After a write the task must be at the target with no other field moved; otherwise someone edited in between.
    nonisolated(nonsending) func readBack(unitID: String, index: Int, source: TaskSource, request: TaskSourceWrite, createdID: String?) async {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard let originID = createdID ?? request.originID else {
            update(unitID, index) { $0.state = .uncertain }; return
        }
        let previous = store.item(id: write.taskID)
        let expected = previous.map(write.change.applied(to:))
        let read: TaskItem?
        do { read = try await withRetries { try await source.read(request.origin, originID: originID) } } catch {
            // The write was accepted; without a read-back the version stays unknown and undo compares the field.
            update(unitID, index) { $0.state = .applied; $0.originID = originID; $0.lastError = "read-back unavailable" }
            if write.isDelete, let previous { store.remove(originIDs: [previous.originID], where: { $0 == previous.origin }) }
            return
        }
        if write.isDelete {
            if let read { store.merge(read); update(unitID, index) { $0.state = .failed("ignored by origin"); $0.originID = originID }; return }
            if let previous { store.remove(originIDs: [previous.originID], where: { $0 == previous.origin }) }
            update(unitID, index) { $0.state = .applied; $0.originID = originID }; return
        }
        guard let current = read else {
            update(unitID, index) { $0.state = .failed("deleted"); $0.originID = originID }; return
        }
        var merged = store.merge(current, id: write.isCreate ? write.taskID : nil)
        if merged.link == nil, let link = write.link { merged.keptLink = link; merged = store.merge(merged) }
        store.resolveParents()
        // Any other field moving means someone edited between the read and the write.
        let moved = expected.map { !sameFields(merged, $0, except: field(write.change, $0)) } ?? false
        let value = write.change.value(of: merged)
        if value == write.change.target && !moved || write.change == .complete && (previous.map { movedOn(merged, from: $0) } ?? false) {
            store.ownVersions[merged.id] = merged.version
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version; $0.originID = originID }
        } else if !moved, let previous, value == write.change.value(of: previous) {
            // Accepted but not stored (e.g. Todoist durations on plans without them): an error, not someone else's edit.
            update(unitID, index) { $0.state = .failed("ignored by origin"); $0.originID = originID }
        } else {
            update(unitID, index) { $0.state = .conflict(value); $0.originID = originID }
        }
    }

    /// A task that repeats, once done: still open, on a later date and with nothing else changed.
    func movedOn(_ item: TaskItem, from previous: TaskItem) -> Bool {
        guard previous.repeats != nil, !previous.completed, !item.completed, TaskDates.isLater(item.due, than: previous.due) else { return false }
        return sameFields(item, previous, except: "due")
    }

    /// Nothing but the written field moved since the read right before the send.
    func sentContinuously(_ write: TaskWrite, _ item: TaskItem) -> Bool {
        guard let from = write.sentFrom else { return false }
        return sameFields(item, write.change.applied(to: from), except: field(write.change, from))
    }

    func sameFields(_ lhs: TaskItem, _ rhs: TaskItem, except field: String) -> Bool {
        // Taking a task may move its status too.
        let status = field == "status" || field == "claim", buckets = status ? [TaskLabels.someday, TaskLabels.waiting] : []
        func labels(_ item: TaskItem) -> Set<String> { Set(item.labels.filter { "label:" + $0 != field && !buckets.contains($0) }) }
        return (field == "title" || lhs.title == rhs.title) && (field == "due" || lhs.due == rhs.due)
            && (field == "estimate" || lhs.estimateMinutes == rhs.estimateMinutes)
            && (field == "completed" || status || lhs.completed == rhs.completed) && (status || lhs.status == rhs.status)
            && labels(lhs) == labels(rhs)
            && (field == "priority" || lhs.priority == rhs.priority) && (field == "place" || lhs.project == rhs.project) && lhs.parentOriginID == rhs.parentOriginID
    }

    /// Where the origin keeps completion and the someday/waiting buckets in one status (Notion), a change to any
    /// of them is a change to that status: one field for conflicts, read-backs and undo.
    /// The units still on their way that `change` would only take back, newest first: withdrawing them leaves nothing to send. nil: it is a change of its own.
    public static func takenBack(by change: TaskChange, of task: String, in units: [TaskWriteUnit]) -> [String]? {
        let here = units.filter { $0.status.isPending && $0.writes.contains { $0.taskID == task && $0.undo == nil } }
        let back: [TaskWriteUnit]
        switch change {
        case .delete: back = here.contains { $0.writes.contains { $0.isCreate && $0.taskID == task } } ? here : []
        case .create, .restore: back = here.filter { $0.writes.contains { $0.isDelete && $0.taskID == task } }
        default:
            back = here.filter { $0.writes.contains { $0.taskID == task && $0.change.field == change.field } }
            // One that began from another value, or that carries more changes, is not undone by this one.
            guard back.allSatisfy({ $0.writes.count == 1 && $0.writes[0].before == change.target }) else { return nil }
        }
        return back.isEmpty ? nil : back.reversed().map(\.id)
    }

    func field(_ change: TaskChange, _ item: TaskItem?) -> String {
        guard item?.status != nil else { return change.field }
        switch change {
        case .complete, .uncomplete, .setStatus: return "status"
        case let .setLabel(label, _) where label == TaskLabels.someday || label == TaskLabels.waiting: return "status"
        default: return change.field
        }
    }

    /// The value compared against the one seen at confirmation: the exact status when the change touches it.
    /// Whether `change` leaves that field as its own: its own field, and taking a task, that may move its status too.
    func moves(_ change: TaskChange, _ item: TaskItem?, _ field: String) -> Bool {
        self.field(change, item) == field || change == .take && field == "status"
    }

    func observed(_ change: TaskChange, _ item: TaskItem?) -> TaskFieldValue {
        if let item, field(change, item) == "status" { return .status(item.status) }
        return change.value(of: item)
    }

    func sourceWrite(_ write: TaskWrite) -> TaskSourceWrite? {
        if case let .create(_, _, origin, parent, _, _, _) = write.change {
            var parentOriginID: String?
            if let parent {
                guard let item = store.item(id: parent), item.origin == origin else { return nil }
                parentOriginID = item.originID
            }
            return TaskSourceWrite(operationID: write.operationID, change: write.change, origin: origin, originID: nil,
                                   parentOriginID: parentOriginID, localID: write.taskID)
        }
        guard let item = store.item(id: write.taskID) else { return nil }
        return TaskSourceWrite(operationID: write.operationID, change: write.change, origin: item.origin,
                               originID: item.originID, localID: item.id, current: item)
    }

    // MARK: Uncertain creates

    nonisolated(nonsending) func reconcileUncertain(in lanes: Set<String>? = nil) async {
        // A move looks only where it was going: it is of that source alone.
        for unit in store.units {
            for (index, write) in unit.writes.enumerated() where write.state == .uncertain {
                guard write.destination.flatMap(lane).map({ lanes?.contains($0) != false }) ?? within(unit, lanes) else { continue }
                guard let origin = write.destination ?? (write.isCreate ? writeOrigin(write) : nil), let sentAt = write.sentAt,
                      now().timeIntervalSince(sentAt) >= Self.uncertainWindow, let source = source(for: origin) else { continue }
                let found: TaskItem?
                do { found = try await source.find(operationID: write.operationID, origin: origin, since: sentAt.addingTimeInterval(-60)) }
                catch let error as TaskSourceError {
                    // A permanent rejection (e.g. missing «Deep Work id» column) means lookup cannot succeed:
                    // move to «unconfirmed» without assuming the page does not exist, instead of looping forever.
                    if case let .rejected(status, message) = error {
                        update(unit.id, index) {
                            $0.lastError = status > 0 ? "\(status) \(message)" : message
                            $0.state = .unconfirmed
                            if write.undo != nil { $0.undo = .failed($0.lastError ?? message) }
                        }
                    }
                    continue
                } catch { continue }
                if let found, write.destination != nil {
                    // The copy is there: it goes on from here.
                    update(unit.id, index) { $0.state = .pending; $0.originID = found.originID }
                } else if let found {
                    var merged = store.merge(found, id: write.taskID)
                    if merged.link == nil, let link = write.link { merged.keptLink = link; merged = store.merge(merged) }
                    store.resolveParents()
                    store.ownVersions[merged.id] = merged.version
                    update(unit.id, index) { $0.state = .applied; $0.appliedVersion = merged.version; $0.originID = found.originID }
                } else {
                    // Not found: «sin confirmar» (only Ángel resends it); if it was being undone, nothing is left to undo.
                    update(unit.id, index) {
                        if write.undo == nil { $0.state = .unconfirmed } else { $0.state = .cancelled; $0.undo = .undone }
                    }
                }
            }
        }
    }

    // MARK: Undo

    /// Reverts the unit's writes in reverse order, only where the task is still at the version Deep Work wrote.
    /// Blocked while an applied unit depends on it. A write never sent is cancelled; one sent without a known result
    /// is reconciled first (read for an update, looked up by operation id for a create) and then reverted.
    @discardableResult
    public nonisolated(nonsending) func undo(unitID: String) async -> TaskWriteUnit? {
        guard let unitIndex = index(of: unitID) else { return nil }
        // What was only said of a task made here goes with it.
        let made = Set(store.units[unitIndex].writes.filter(\.isCreate).map(\.taskID))
        let dependents = store.units.filter { other in
            other.dependsOn.contains(unitID) && !other.writes.allSatisfy { made.contains($0.taskID) } && other.writes.contains { $0.state == .applied && $0.undo != .undone }
        }.map(\.id)
        store.units[unitIndex].undoBlockedBy = dependents
        persist()
        guard dependents.isEmpty else { return store.units[unitIndex] }
        store.units[unitIndex].waitingOn = []
        for index in store.units[unitIndex].writes.indices.reversed() {
            let write = store.units[unitIndex].writes[index]
            guard write.undo != .undone else { continue }
            switch write.state {
            case .pending where write.sentAt == nil, .unconfirmed: update(unitID, index) { $0.state = .cancelled }
            case .pending, .uncertain, .applied:
                // The undo's operation id is on disk before anything is read or sent for it.
                update(unitID, index) {
                    $0.undo = .pending
                    if $0.undoOperationID == nil { $0.undoOperationID = UUID().uuidString }
                }
            default: break
            }
        }
        let own = lanes(of: store.units[unitIndex])
        await reconcileUncertain(in: own)
        await resumeUndos(in: own)
        return store.units.first { $0.id == unitID }
    }

    nonisolated(nonsending) func resumeUndos(in lanes: Set<String>? = nil) async {
        for unit in store.units where unit.undoBlockedBy.isEmpty && within(unit, lanes) {
            for (index, write) in unit.writes.enumerated().reversed() where write.undo == .pending {
                switch write.state {
                case .applied: await undoWrite(unitID: unit.id, index: index)
                case .pending: await reconcileSent(unitID: unit.id, index: index)
                default: break // uncertain: `reconcileUncertain` decides after the request window
                }
                // It turned out not to be there, or to be another's: nothing is left to take back, and «deshaciendo…» ends.
                switch store.units.first(where: { $0.id == unit.id })?.writes[index] {
                case let write? where write.undo == .pending:
                    switch write.state {
                    case .failed, .expired: update(unit.id, index) { $0.state = .cancelled; $0.undo = .undone }
                    case .conflict: update(unit.id, index) { $0.undo = .conflict }
                    default: break
                    }
                default: break
                }
            }
        }
    }

    /// A write that left without a known result, now being undone: find out whether it reached the origin.
    nonisolated(nonsending) func reconcileSent(unitID: String, index: Int) async {
        let write = store.units[self.index(of: unitID)!].writes[index]
        // Finished first, and then brought back whole.
        if crosses(write) { if await relocate(unitID: unitID, index: index) { await undoRelocation(unitID: unitID, index: index) }; return }
        if write.isCreate {
            guard let origin = writeOrigin(write), let source = source(for: origin) else {
                update(unitID, index) { $0.undo = .failed("unknown task") }; return
            }
            guard source.idempotentCreates else { update(unitID, index) { $0.state = .uncertain }; return }
            // Same operation id: the origin answers with the copy it already has, or creates it to be discarded.
            if await send(unitID: unitID, index: index, fresh: true) { await undoWrite(unitID: unitID, index: index) }
            return
        }
        guard let cached = target(write), let source = source(for: cached.origin) else {
            update(unitID, index) { $0.undo = .failed("unknown task") }; return
        }
        let current: TaskItem?
        do { current = try await withRetries { try await source.read(cached.origin, originID: cached.originID) } }
        catch { undoStop(unitID, index, error); return }
        guard let current else {
            store.remove(originIDs: [cached.originID], where: { $0 == cached.origin })
            if write.isDelete {
                update(unitID, index) { $0.state = .applied; $0.originID = cached.originID }
                await undoWrite(unitID: unitID, index: index); return
            }
            update(unitID, index) { $0.state = .failed("deleted"); $0.undo = .failed("deleted") }; return
        }
        let merged = store.merge(current, id: write.taskID)
        // It got there, though it is open: it repeats.
        if write.change == .complete, let from = write.sentFrom, movedOn(merged, from: from) {
            store.ownVersions[merged.id] = merged.version
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version; $0.undo = .failed("repeats") }; return
        }
        guard write.change.value(of: merged) == write.change.target else {
            update(unitID, index) { $0.state = .cancelled; $0.undo = .undone }; return
        }
        guard sentContinuously(write, merged) else {
            // Another field moved since the send: the target may be ours, but the version is not; nothing is reverted.
            noteOutsideEdit(merged)
            update(unitID, index) { $0.state = .applied; $0.changedOutside = true; $0.undo = .conflict }; return
        }
        store.ownVersions[merged.id] = merged.version
        update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version }
        await undoWrite(unitID: unitID, index: index)
    }

    /// Each attempt reads the task and checks it is still as Deep Work left it before sending the revert; the result
    /// is read back before it counts as undone.
    nonisolated(nonsending) func undoWrite(unitID: String, index: Int) async {
        let write = store.units[self.index(of: unitID)!].writes[index]
        if write.isDelete { await undoDelete(unitID: unitID, index: index); return }
        if crossed(write) { await undoRelocation(unitID: unitID, index: index); return }
        // Since then it may live somewhere else.
        guard let origin = writeOrigin(write), let originID = (write.isCreate ? write.originID : store.item(id: write.taskID)?.originID) ?? write.originID,
              let source = source(for: origin), let undoID = write.undoOperationID else {
            update(unitID, index) { $0.undo = .failed("unknown task") }; return
        }
        let restore = write.isCreate ? nil : write.change == .take ? .leave(status: write.sentFrom?.status) : write.before.flatMap(write.change.inverse(restoring:))
        if !write.isCreate, restore == nil { update(unitID, index) { $0.undo = .failed("nothing to restore") }; return }
        var seen: TaskItem?
        var attempt = 0
        while true {
            attempt += 1
            let current: TaskItem?
            do { current = try await withRetries { try await source.read(origin, originID: originID) } }
            catch { undoStop(unitID, index, error); return }
            let sent = store.units[self.index(of: unitID)!].writes[index].undoSentAt != nil
            guard let current else {
                if write.isCreate && sent {
                    store.remove(originIDs: [originID], where: { $0 == origin }); update(unitID, index) { $0.undo = .undone }
                } else {
                    update(unitID, index) { $0.undo = .failed("deleted") }
                }
                return
            }
            // One that repeats went to its next date and is open: opening it again changes nothing, and that is not undoing it.
            if write.change == .complete, let from = write.sentFrom, movedOn(current, from: from) {
                store.merge(current); update(unitID, index) { $0.undo = .failed("repeats") }; return
            }
            if let restore, sent, restore.value(of: current) == restore.target {
                // An earlier attempt reached the origin and its answer was lost.
                finishRestore(unitID, index, restore, back: current, before: seen); return
            }
            guard undoable(unitID: unitID, index: index, current: current) else {
                store.merge(current); update(unitID, index) { $0.undo = .conflict }; return
            }
            seen = current
            update(unitID, index) { if $0.undoSentAt == nil { $0.undoSentAt = self.now() } }
            guard persistError == nil else {
                if !sent { store.units[self.index(of: unitID)!].writes[index].undoSentAt = nil }
                return
            }
            do {
                if let restore {
                    _ = try await source.apply(TaskSourceWrite(operationID: undoID, change: restore, origin: origin,
                                                               originID: originID, localID: write.taskID, current: current))
                } else {
                    try await source.discard(origin, originID: originID, operationID: undoID)
                }
            } catch let error as TaskSourceError where error.isRetryable {
                update(unitID, index) { $0.lastError = String(describing: error) }
                guard attempt < maxAttempts, let wait = delay(attempt, error) else { return } // «deshaciendo…»; the next pass reads first
                await sleep(wait); continue
            } catch {
                undoStop(unitID, index, error); return
            }
            let back: TaskItem?
            do { back = try await withRetries { try await source.read(origin, originID: originID) } } catch {
                // Not confirmed: stays «deshaciendo…» and the next pass reads it again.
                update(unitID, index) { $0.lastError = "read-back unavailable" }; return
            }
            if let restore {
                guard let back else { update(unitID, index) { $0.undo = .failed("deleted") }; return }
                finishRestore(unitID, index, restore, back: back, before: current)
            } else if back == nil {
                store.remove(originIDs: [originID], where: { $0 == origin }); update(unitID, index) { $0.undo = .undone }
            } else {
                store.merge(back!); update(unitID, index) { $0.undo = .failed("ignored by origin") }
            }
            return
        }
    }

    /// Puts a deleted task back from the copy read right before the delete: Notion takes the same page out of the
    /// trash; Todoist creates it again (same `uuid` on a retry) and the local id moves to the new origin id.
    /// A task that reads again (an earlier attempt whose answer was lost, or restored by hand) counts as back.
    nonisolated(nonsending) func undoDelete(unitID: String, index: Int) async {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard let copy = write.sentFrom, let source = source(for: copy.origin), let undoID = write.undoOperationID else {
            update(unitID, index) { $0.undo = .failed("unknown task") }; return
        }
        var attempt = 0
        while true {
            attempt += 1
            let originID = store.units[self.index(of: unitID)!].writes[index].originID ?? copy.originID
            let current: TaskItem?
            do { current = try await withRetries { try await source.read(copy.origin, originID: originID) } }
            catch { undoStop(unitID, index, error); return }
            if let current {
                if await bringUnder(current, unitID, index, source) { back(unitID, index, current) }
                return
            }
            update(unitID, index) { if $0.undoSentAt == nil { $0.undoSentAt = self.now() } }
            guard persistError == nil else { return }
            let restored: String?
            do {
                restored = try await source.apply(TaskSourceWrite(operationID: undoID, change: .restore(copy), origin: copy.origin,
                                                                  originID: originID, parentOriginID: copy.parentOriginID,
                                                                  localID: write.taskID))
            } catch let error as TaskSourceError where error.isRetryable {
                update(unitID, index) { $0.lastError = String(describing: error) }
                guard attempt < maxAttempts, let wait = delay(attempt, error) else { return }
                await sleep(wait); continue
            } catch {
                undoStop(unitID, index, error); return
            }
            // Kept before the read-back: a later pass reads the new task instead of creating it again.
            let backID = restored ?? originID
            update(unitID, index) { $0.originID = backID }
            let read: TaskItem?
            do { read = try await withRetries { try await source.read(copy.origin, originID: backID) } } catch {
                update(unitID, index) { $0.lastError = "read-back unavailable" }; return
            }
            guard let read else { update(unitID, index) { $0.undo = .failed("ignored by origin") }; return }
            if await bringUnder(read, unitID, index, source) { back(unitID, index, read) }
            return
        }
    }

    /// The open subtasks of a task as its origin has them now, each after the one it hangs from.
    func under(_ id: String, _ source: TaskSource) async -> [TaskWrite.Gone]? {
        var found: [TaskItem] = [], level = [id]
        while !level.isEmpty {
            let next = store.items.filter { item in item.parentID.map(level.contains) == true && !item.completed && item.id != id && !found.contains { $0.id == item.id } }
            found += next; level = next.map(\.id)
        }
        var gone: [TaskWrite.Gone] = []
        for item in found {
            var now = item
            do {
                guard let read = try await source.read(item.origin, originID: item.originID), !read.completed else { continue }
                now = read; now.id = item.id
            } catch {} // As it was the last time.
            gone.append(.init(item: now))
        }
        return gone.isEmpty ? nil : gone
    }
    /// The subtasks that went with it, under the task as it is now. Those still there are left alone, and one its origin does not take again does not
    /// keep the rest from coming back. False: it goes on in the next pass.
    func bringUnder(_ parent: TaskItem, _ unitID: String, _ index: Int, _ source: TaskSource) async -> Bool {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard let gone = write.sentWith, let old = write.sentFrom?.originID else { return true }
        // From now on it is the same task, also if this goes on later.
        store.merge(parent, id: write.taskID)
        func note(_ place: Int, _ change: (inout TaskWrite.Gone) -> Void) { update(unitID, index) { change(&$0.sentWith![place]) } }
        var places = [old: parent.originID]
        for (place, child) in gone.enumerated() where child.lost != true {
            let item = child.item
            do {
                if child.made == nil, try await withRetries({ try await source.read(item.origin, originID: item.originID) }) != nil { places[item.originID] = item.originID; continue }
                var made = child.made
                if made == nil {
                    var copy = item; copy.parentOriginID = item.parentOriginID.map { places[$0] ?? parent.originID }
                    let request = TaskSourceWrite(operationID: child.operationID, change: .restore(copy), origin: item.origin, originID: item.originID, parentOriginID: copy.parentOriginID, localID: item.id)
                    made = try await withRetries { try await source.apply(request) }
                    note(place) { $0.made = made }
                }
                guard let made else { note(place) { $0.lost = true }; continue }
                places[item.originID] = made
                // Taken away again meanwhile by somebody else: it stays so.
                guard let back = try await withRetries({ try await source.read(item.origin, originID: made) }) else { continue }
                store.remove(originIDs: [item.originID], where: { $0 == item.origin })
                let merged = store.merge(back, id: item.id); store.ownVersions[merged.id] = merged.version
            } catch let error as TaskSourceError where error.isRetryable {
                update(unitID, index) { $0.lastError = String(describing: error) }; return false
            } catch { note(place) { $0.lost = true; $0.made = nil } }
        }
        return true
    }

    func back(_ unitID: String, _ index: Int, _ item: TaskItem) {
        let merged = store.merge(item, id: store.units[self.index(of: unitID)!].writes[index].taskID)
        store.resolveParents()
        store.ownVersions[merged.id] = merged.version
        update(unitID, index) { $0.originID = item.originID; $0.undo = .undone }
    }

    /// Undone only when the read shows the restored value; the version becomes Deep Work's own only when nothing
    /// else moved since the read before the revert.
    func finishRestore(_ unitID: String, _ index: Int, _ restore: TaskChange, back: TaskItem, before: TaskItem?) {
        let write = store.units[self.index(of: unitID)!].writes[index]
        let merged = store.merge(back)
        let moved = before.map { !sameFields(merged, restore.applied(to: $0), except: field(restore, $0)) }
        if restore.value(of: merged) == restore.target {
            if moved == false { store.ownVersions[merged.id] = merged.version }
            update(unitID, index) { $0.undo = .undone }
        } else if moved != true, write.change.value(of: merged) == write.change.target {
            update(unitID, index) { $0.undo = .failed("ignored by origin") }
        } else {
            update(unitID, index) { $0.undo = .conflict }
        }
    }

    /// Still as Deep Work left it: no outside edit since this write, the field still holds what it wrote, and the
    /// version is the one Deep Work last left.
    func undoable(unitID: String, index: Int, current: TaskItem) -> Bool {
        let write = store.units[self.index(of: unitID)!].writes[index]
        if write.changedOutside == true { return false }
        if !write.isCreate, write.change.value(of: current) != write.change.target { return false }
        return expectedVersion(unitID: unitID, index: index).map { $0 == current.version } ?? true
    }

    func undoStop(_ unitID: String, _ index: Int, _ error: Error) {
        switch error as? TaskSourceError {
        case .network?, .unsent?, .retryable?: update(unitID, index) { $0.lastError = String(describing: error) }
        case let .rejected(status, message)?: update(unitID, index) { $0.undo = .failed("\(status) \(message)") }
        case .uncertain?: update(unitID, index) { $0.undo = .conflict }
        default: update(unitID, index) { $0.undo = .failed(String(describing: error)) }
        }
    }

    /// The version Deep Work last left on the task (after its own writes and undos). A later write by Deep Work
    /// that is still applied and touches the same field (any field, for a create) blocks the revert.
    func expectedVersion(unitID: String, index: Int) -> String? {
        let unitIndex = self.index(of: unitID)!, write = store.units[unitIndex].writes[index]
        let item = store.item(id: write.taskID)
        for (position, unit) in store.units.enumerated() where position >= unitIndex {
            for (other, later) in unit.writes.enumerated() where position > unitIndex || other > index {
                guard later.taskID == write.taskID, later.state == .applied, later.undo != .undone else { continue }
                if write.isCreate || crossed(write) || field(later.change, item) == field(write.change, item) { return "superseded by \(later.operationID)" }
            }
        }
        return store.ownVersions[write.taskID] ?? write.appliedVersion
    }

    /// The task a write targets. A delete that left may already be out of the cache (a refresh after a restart saw
    /// it gone before its answer was known): the copy it was sent from still names it.
    func target(_ write: TaskWrite) -> TaskItem? {
        if let item = store.item(id: write.taskID) { return item }
        guard write.isDelete || write.destination != nil, write.sentAt != nil, var copy = write.sentFrom else { return nil }
        copy.id = write.taskID
        return copy
    }

    func writeOrigin(_ write: TaskWrite) -> TaskOrigin? {
        if case let .create(_, _, origin, _, _, _, _) = write.change { return origin }
        return store.item(id: write.taskID)?.origin
    }

    // MARK: Helpers

    /// Retries network, 5xx and 429 with growing waits (or `Retry-After`); anything else is thrown at once.
    nonisolated(nonsending) func withRetries<T>(_ work: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            attempt += 1
            do { return try await work() } catch let error as TaskSourceError {
                guard attempt < maxAttempts, error.isRetryable, let wait = delay(attempt, error) else { throw error }
                await sleep(wait)
            }
        }
    }

    /// The longest an origin is waited for with everything else behind it.
    static let longestWait: TimeInterval = 10
    /// nil: it asks for longer than that. What was to be sent stays here, and goes with the next reading.
    func delay(_ attempt: Int, _ error: TaskSourceError) -> TimeInterval? {
        if case let .retryable(_, retryAfter?) = error { return (0...Self.longestWait).contains(retryAfter) ? retryAfter : nil }
        return baseDelay * pow(2, Double(attempt - 1))
    }

    func stop(_ unitID: String, _ index: Int, _ error: Error) -> Check {
        switch error as? TaskSourceError {
        case .network?, .unsent?, .retryable?: update(unitID, index) { $0.lastError = String(describing: error) }
        case let .rejected(status, message)?: update(unitID, index) { $0.state = .failed("\(status) \(message)") }
        default: update(unitID, index) { $0.state = .failed(String(describing: error)) }
        }
        return .stop
    }

    func source(for origin: TaskOrigin) -> TaskSource? { sources.first { $0.handles(origin) } }
    func index(of unitID: String) -> Int? { store.units.firstIndex { $0.id == unitID } }

    func update(_ unitID: String, _ index: Int, _ change: (inout TaskWrite) -> Void) {
        guard let unitIndex = self.index(of: unitID) else { return }
        let before = store.units[unitIndex].writes[index].state
        change(&store.units[unitIndex].writes[index])
        if before != .applied, store.units[unitIndex].writes[index].state == .applied { store.units[unitIndex].writes[index].appliedAt = now() }
        persist()
    }

    func persist() {
        do { try store.save(); persistError = nil } catch { persistError = String(describing: error) }
    }
}
