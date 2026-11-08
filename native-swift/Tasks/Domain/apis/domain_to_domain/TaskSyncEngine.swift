import Foundation

/// Applies confirmed units with the write contract of docs/ORGANIZER-VERIFICATION.md: read right before writing,
/// never overwrite a field changed since confirmation, retry only network/5xx/429 with the same operation id,
/// read back after writing, undo in reverse order under the version condition. One unit or source failing never
/// stops the others. Every state change is persisted before the next request. Use from one task at a time.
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

    /// Incremental pull of every source, then reconciliation of uncertain creates and pending undos.
    public func refresh() async {
        for source in sources {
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
                sourceErrors[source.cursorKey] = String(describing: error)
            }
        }
        await reconcileUncertain()
        await resumeUndos()
    }

    // MARK: Writing

    /// Records the units (operation ids and confirmed values) before sending anything, then applies them in
    /// dependency order. Returns the stored units after this pass.
    @discardableResult
    public func confirm(units: [TaskWriteUnit]) async -> [TaskWriteUnit] {
        for var unit in units where !store.units.contains(where: { $0.id == unit.id }) {
            unit.confirmedAt = now()
            for index in unit.writes.indices where !unit.writes[index].isCreate {
                if let item = store.item(id: unit.writes[index].taskID) {
                    unit.writes[index].before = unit.writes[index].change.value(of: item)
                } else {
                    unit.writes[index].state = .failed("unknown task")
                }
            }
            store.units.append(unit)
        }
        persist()
        for id in ordered(units.map(\.id)) { await process(unitID: id) }
        return units.compactMap { unit in store.units.first { $0.id == unit.id } }
    }

    /// Sends what is still pending (after a restart or a lost connection) and pending undos.
    @discardableResult
    public func resume() async -> [TaskWriteUnit] {
        for id in ordered(store.units.filter { $0.status.isPending }.map(\.id)) { await process(unitID: id) }
        await resumeUndos()
        return pending
    }

    /// «Volver a crear en Notion»: resends an unconfirmed create with the same operation id.
    @discardableResult
    public func resendUnconfirmed(unitID: String) async -> TaskWriteUnit? {
        guard let unitIndex = index(of: unitID) else { return nil }
        for index in store.units[unitIndex].writes.indices where store.units[unitIndex].writes[index].state == .unconfirmed {
            store.units[unitIndex].writes[index].state = .pending
        }
        persist()
        await process(unitID: unitID)
        return store.units.first { $0.id == unitID }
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

    func process(unitID: String) async {
        guard let unitIndex = index(of: unitID) else { return }
        let unit = store.units[unitIndex]
        let waiting = unit.dependsOn.filter { dependency in store.units.first { $0.id == dependency }?.status != .applied }
        store.units[unitIndex].waitingOn = waiting
        persist()
        guard waiting.isEmpty, unit.writes.allSatisfy({ $0.undo == nil }) else { return }

        // Pre-check everything the unit touches; if any write cannot go, nothing of the unit is sent.
        var pendingIndices = unit.writes.indices.filter { unit.writes[$0].state == .pending }
        guard unit.writes.allSatisfy({ $0.state == .pending || $0.state == .applied }) else { return }
        var stopped = false
        for index in pendingIndices where !unit.writes[index].isCreate {
            switch await check(unitID: unitID, index: index) {
            case .send: break
            case .done: pendingIndices.removeAll { $0 == index }
            case .stop: stopped = true
            }
        }
        if stopped { persist(); return }

        for index in pendingIndices {
            guard await send(unitID: unitID, index: index) else { return }
        }
    }

    enum Check { case send, done, stop }

    /// Reads field and version right before writing.
    func check(unitID: String, index: Int) async -> Check {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard let cached = store.item(id: write.taskID), let source = source(for: cached.origin) else {
            update(unitID, index) { $0.state = .failed("unknown task") }; return .stop
        }
        let current: TaskItem?
        do { current = try await withRetries { try await source.read(cached.origin, originID: cached.originID) } }
        catch { return stop(unitID, index, error) }
        guard let current else {
            store.remove(originIDs: [cached.originID], where: { $0 == cached.origin })
            update(unitID, index) { $0.state = .failed("deleted") }; return .stop
        }
        let merged = store.merge(current)
        let value = write.change.value(of: merged)
        if value == write.change.target {
            store.ownVersions[merged.id] = merged.version
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version }; return .done
        }
        if value != write.before { update(unitID, index) { $0.state = .conflict(value) }; return .stop }
        if case let .setDue(due?) = write.change, TaskDates.passed(due, now: now(), calendar: calendar) {
            update(unitID, index) { $0.state = .expired }; return .stop
        }
        return .send
    }

    /// Sends one write with retries, then reads it back. Returns false when the unit must stop here.
    func send(unitID: String, index: Int) async -> Bool {
        var attempt = 0
        while true {
            attempt += 1
            if attempt > 1, !store.units[self.index(of: unitID)!].writes[index].isCreate {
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
            update(unitID, index) { if $0.sentAt == nil { $0.sentAt = self.now() } }
            // The operation id must be on disk before the request leaves.
            guard persistError == nil else { return false }
            do {
                let createdID = try await source.apply(request)
                await readBack(unitID: unitID, index: index, source: source, request: request, createdID: createdID)
                return store.units[self.index(of: unitID)!].writes[index].state == .applied
            } catch let error as TaskSourceError {
                switch error {
                case .network, .retryable:
                    update(unitID, index) { $0.lastError = String(describing: error) }
                    guard attempt < maxAttempts else { return false }
                    await sleep(delay(attempt, error))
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
    func readBack(unitID: String, index: Int, source: TaskSource, request: TaskSourceWrite, createdID: String?) async {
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
            return
        }
        guard let current = read else {
            update(unitID, index) { $0.state = .failed("deleted"); $0.originID = originID }; return
        }
        let merged = store.merge(current, id: write.isCreate ? write.taskID : nil)
        store.resolveParents()
        if merged.id != write.taskID { update(unitID, index) { $0.taskID = merged.id } }
        // Any other field moving means someone edited between the read and the write.
        let moved = expected.map { !sameFields(merged, $0, except: write.change.field) } ?? false
        let value = write.change.value(of: merged)
        if value == write.change.target && !moved {
            store.ownVersions[merged.id] = merged.version
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = merged.version; $0.originID = originID }
        } else if !moved, let previous, value == write.change.value(of: previous) {
            // Accepted but not stored (e.g. Todoist durations on plans without them): an error, not someone else's edit.
            update(unitID, index) { $0.state = .failed("ignored by origin"); $0.originID = originID }
        } else {
            update(unitID, index) { $0.state = .conflict(value); $0.originID = originID }
        }
    }

    func sameFields(_ lhs: TaskItem, _ rhs: TaskItem, except field: String) -> Bool {
        (field == "title" || lhs.title == rhs.title) && (field == "due" || lhs.due == rhs.due)
            && (field == "estimate" || lhs.estimateMinutes == rhs.estimateMinutes) && (field == "completed" || lhs.completed == rhs.completed)
            && Set(lhs.labels.filter { "label:" + $0 != field }) == Set(rhs.labels.filter { "label:" + $0 != field })
    }

    func sourceWrite(_ write: TaskWrite) -> TaskSourceWrite? {
        if case let .create(_, _, origin, parent) = write.change {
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

    func reconcileUncertain() async {
        for unit in store.units {
            for (index, write) in unit.writes.enumerated() where write.state == .uncertain {
                guard case let .create(_, _, origin, _) = write.change, let sentAt = write.sentAt,
                      now().timeIntervalSince(sentAt) >= Self.uncertainWindow, let source = source(for: origin) else { continue }
                let found: TaskItem?
                do { found = try await source.find(operationID: write.operationID, origin: origin, since: sentAt.addingTimeInterval(-60)) }
                catch { continue }
                if let found {
                    let merged = store.merge(found, id: write.taskID)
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

    /// Reverts the unit's applied writes in reverse order, only where the task is still at the version Deep Work
    /// wrote. Blocked while an applied unit depends on it. Pending writes are cancelled first.
    @discardableResult
    public func undo(unitID: String) async -> TaskWriteUnit? {
        guard let unitIndex = index(of: unitID) else { return nil }
        let dependents = store.units.filter { other in
            other.dependsOn.contains(unitID) && other.writes.contains { $0.state == .applied && $0.undo != .undone }
        }.map(\.id)
        store.units[unitIndex].undoBlockedBy = dependents
        persist()
        guard dependents.isEmpty else { return store.units[unitIndex] }
        store.units[unitIndex].waitingOn = []
        for index in store.units[unitIndex].writes.indices.reversed() {
            let write = store.units[unitIndex].writes[index]
            switch write.state {
            case .pending, .unconfirmed: update(unitID, index) { $0.state = .cancelled }
            case .uncertain: update(unitID, index) { $0.undo = .pending }
            case .applied:
                update(unitID, index) {
                    $0.undo = .pending
                    if $0.undoOperationID == nil { $0.undoOperationID = UUID().uuidString }
                }
                await undoWrite(unitID: unitID, index: index)
            default: break
            }
        }
        await reconcileUncertain()
        await resumeUndos()
        return store.units.first { $0.id == unitID }
    }

    func resumeUndos() async {
        for unit in store.units where unit.undoBlockedBy.isEmpty {
            for (index, write) in unit.writes.enumerated().reversed() where write.undo == .pending && write.state == .applied {
                await undoWrite(unitID: unit.id, index: index)
            }
        }
    }

    func undoWrite(unitID: String, index: Int) async {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard let origin = writeOrigin(write), let originID = write.originID ?? store.item(id: write.taskID)?.originID,
              let source = source(for: origin), let undoID = write.undoOperationID else {
            update(unitID, index) { $0.undo = .failed("unknown task") }; return
        }
        do {
            guard let current = try await withRetries({ try await source.read(origin, originID: originID) }) else {
                update(unitID, index) { $0.undo = .failed("deleted") }; return
            }
            let expected = expectedVersion(unitID: unitID, index: index)
            let unchanged = expected.map { $0 == current.version } ?? (write.change.value(of: current) == write.change.target)
            guard unchanged else { store.merge(current); update(unitID, index) { $0.undo = .conflict }; return }
            if write.isCreate {
                try await withRetries { try await source.discard(origin, originID: originID, operationID: undoID) }
                store.remove(originIDs: [originID], where: { $0 == origin })
            } else {
                guard let before = write.before, let inverse = write.change.inverse(restoring: before) else {
                    update(unitID, index) { $0.undo = .failed("nothing to restore") }; return
                }
                let request = TaskSourceWrite(operationID: undoID, change: inverse, origin: origin, originID: originID,
                                              localID: write.taskID, current: current)
                _ = try await withRetries { try await source.apply(request) }
                if let back = try? await withRetries({ try await source.read(origin, originID: originID) }) {
                    store.ownVersions[store.merge(back).id] = back.version
                }
            }
            update(unitID, index) { $0.undo = .undone }
        } catch let error as TaskSourceError {
            switch error {
            case .network, .retryable: update(unitID, index) { $0.lastError = String(describing: error) }
            case let .rejected(status, message): update(unitID, index) { $0.undo = .failed("\(status) \(message)") }
            case .uncertain: update(unitID, index) { $0.undo = .conflict }
            }
        } catch {
            update(unitID, index) { $0.undo = .failed(String(describing: error)) }
        }
    }

    /// The version Deep Work last left on the task (after its own writes and undos). A later write by Deep Work
    /// that is still applied and touches the same field (any field, for a create) blocks the revert.
    func expectedVersion(unitID: String, index: Int) -> String? {
        let unitIndex = self.index(of: unitID)!, write = store.units[unitIndex].writes[index]
        for (position, unit) in store.units.enumerated() where position >= unitIndex {
            for (other, later) in unit.writes.enumerated() where position > unitIndex || other > index {
                guard later.taskID == write.taskID, later.state == .applied, later.undo != .undone else { continue }
                if write.isCreate || later.change.field == write.change.field { return "superseded by \(later.operationID)" }
            }
        }
        return store.ownVersions[write.taskID] ?? write.appliedVersion
    }

    func writeOrigin(_ write: TaskWrite) -> TaskOrigin? {
        if case let .create(_, _, origin, _) = write.change { return origin }
        return store.item(id: write.taskID)?.origin
    }

    // MARK: Helpers

    /// Retries network, 5xx and 429 with growing waits (or `Retry-After`); anything else is thrown at once.
    func withRetries<T>(_ work: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            attempt += 1
            do { return try await work() } catch let error as TaskSourceError {
                guard attempt < maxAttempts, error.isRetryable else { throw error }
                await sleep(delay(attempt, error))
            }
        }
    }

    func delay(_ attempt: Int, _ error: TaskSourceError) -> TimeInterval {
        if case let .retryable(_, retryAfter?) = error { return retryAfter }
        return baseDelay * pow(2, Double(attempt - 1))
    }

    func stop(_ unitID: String, _ index: Int, _ error: Error) -> Check {
        switch error as? TaskSourceError {
        case .network?, .retryable?: update(unitID, index) { $0.lastError = String(describing: error) }
        case let .rejected(status, message)?: update(unitID, index) { $0.state = .failed("\(status) \(message)") }
        default: update(unitID, index) { $0.state = .failed(String(describing: error)) }
        }
        return .stop
    }

    func source(for origin: TaskOrigin) -> TaskSource? { sources.first { $0.handles(origin) } }
    func index(of unitID: String) -> Int? { store.units.firstIndex { $0.id == unitID } }

    func update(_ unitID: String, _ index: Int, _ change: (inout TaskWrite) -> Void) {
        guard let unitIndex = self.index(of: unitID) else { return }
        change(&store.units[unitIndex].writes[index])
        persist()
    }

    func persist() {
        do { try store.save(); persistError = nil } catch { persistError = String(describing: error) }
    }
}
