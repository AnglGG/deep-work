import Foundation

/// A task that goes to another origin (Todoist → Notion): made there, taken away from here and still the same one for Deep Work, with its
/// blocks and its time. What it has here goes last, once the copy is known to be there; stopped anywhere, the next pass goes on.
extension TaskSyncEngine {
    /// Still to leave its origin.
    func crosses(_ write: TaskWrite) -> Bool { write.destination.map { to in write.state != .applied && target(write).map { $0.origin != to } == true } ?? false }
    /// It left it.
    func crossed(_ write: TaskWrite) -> Bool { write.destination.map { to in write.sentFrom.map { $0.origin != to } == true } ?? false }

    /// Returns false when the unit must stop here.
    nonisolated(nonsending) func relocate(unitID: String, index: Int) async -> Bool {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard case let .move(to, place) = write.change, let here = target(write), let old = source(for: here.origin), let new = source(for: to) else {
            update(unitID, index) { $0.state = .failed("unknown task") }; return false
        }
        do {
            if write.originID == nil {
                // It left in an earlier pass and nobody knows whether it got there: looked up by its operation id.
                if write.sentAt != nil, !new.idempotentCreates { update(unitID, index) { $0.state = .uncertain }; return false }
                guard var current = try await withRetries({ try await old.read(here.origin, originID: here.originID) }) else {
                    update(unitID, index) { $0.state = .failed("deleted") }; return false
                }
                current = store.merge(current, id: write.taskID)
                // What the other origin would not keep stays whole where it is.
                guard current.repeats == nil, !current.completed, current.parentOriginID == nil, !store.items.contains(where: { $0.parentID == current.id }) else {
                    update(unitID, index) { $0.state = .failed("no se puede llevar a otro sitio") }; return false
                }
                let text = try await withRetries { try await old.notes(current.origin, originID: current.originID) } ?? current.notes
                let link = current.keptLink.flatMap { text?.contains($0) == true ? nil : $0 }, notes = [link, text].compactMap { $0 }.joined(separator: "\n")
                update(unitID, index) { if $0.sentAt == nil { $0.sentAt = self.now() }; $0.sentFrom = current }
                guard persistError == nil else { if write.sentAt == nil { store.units[self.index(of: unitID)!].writes[index].sentAt = nil }; return false }
                let create = TaskChange.create(title: current.title, due: current.due ?? current.deadline.map { TaskDue(date: $0) }, origin: to, parent: nil, place: place, link: notes.isEmpty ? nil : notes)
                do {
                    let made = try await withRetries { try await new.apply(TaskSourceWrite(operationID: write.operationID, change: create, origin: to, originID: nil, localID: write.operationID)) }
                    guard let made else { update(unitID, index) { $0.state = .uncertain }; return false }
                    update(unitID, index) { $0.originID = made }
                } catch let error as TaskSourceError {
                    if case .uncertain = error { update(unitID, index) { $0.state = .uncertain; $0.lastError = String(describing: error) }; return false }
                    // Never taken: the next pass begins again.
                    let never = switch error { case .unsent, .retryable(429, _): write.sentAt == nil; default: false }
                    if never { update(unitID, index) { $0.sentAt = nil } }
                    throw error
                }
            }
            let going = store.units[self.index(of: unitID)!].writes[index]
            guard let made = going.originID, let from = going.sentFrom else { update(unitID, index) { $0.state = .failed("unknown task") }; return false }
            func dropCopy() async throws { try await withRetries { try await new.discard(to, originID: made, operationID: UUID().uuidString) } }
            guard var copy = try await withRetries({ try await new.read(to, originID: made) }) else {
                // Somebody threw the copy away: here it stays, if it is still here.
                update(unitID, index) { $0.state = .failed("ignored by origin") }; return false
            }
            let rest = (from.priority == 4 || from.priority == copy.priority ? [] : [TaskChange.setPriority(from.priority)])
                + (from.estimateMinutes == copy.estimateMinutes ? [] : [.setEstimate(from.estimateMinutes)])
                + from.labels.filter { !copy.labels.contains($0) }.map { .setLabel($0, add: true) }
            for change in rest {
                let request = TaskSourceWrite(operationID: UUID().uuidString, change: change, origin: to, originID: made, localID: write.taskID, current: copy)
                // A board without that column goes without it.
                do { _ = try await withRetries { try await new.apply(request) }; copy = change.applied(to: copy) } catch let error as TaskSourceError { if case .rejected = error { continue }; throw error }
            }
            if let now = try await withRetries({ try await old.read(from.origin, originID: from.originID) }) {
                guard sameFields(now, from, except: ""), now.notes == from.notes else {
                    // Changed here while it waited half way: the copy is of before, and it is made again.
                    try await dropCopy()
                    update(unitID, index) { $0.originID = nil; $0.sentAt = nil; $0.sentFrom = nil; $0.operationID = UUID().uuidString }
                    store.merge(now, id: write.taskID); return false
                }
                let delete = TaskSourceWrite(operationID: UUID().uuidString, change: .delete, origin: from.origin, originID: from.originID, localID: write.taskID, current: now)
                do {
                    _ = try await withRetries { try await old.apply(delete) }
                    if try await withRetries({ try await old.read(from.origin, originID: from.originID) }) != nil { throw TaskSourceError.rejected(status: 0, message: "ignored by origin") }
                } catch let error as TaskSourceError {
                    if case .rejected = error { try await dropCopy() }
                    throw error
                }
            }
            guard let read = try await withRetries({ try await new.read(to, originID: made) }) else { update(unitID, index) { $0.state = .failed("deleted") }; return false }
            let moved = settle(read, as: write.taskID, instead: from)
            update(unitID, index) { $0.state = .applied; $0.appliedVersion = moved.version }
            return true
        } catch { _ = stop(unitID, index, error); return false }
    }

    /// Back where it was: first there, and then the copy goes.
    nonisolated(nonsending) func undoRelocation(unitID: String, index: Int) async {
        let write = store.units[self.index(of: unitID)!].writes[index]
        guard let to = write.destination, let from = write.sentFrom, let made = write.originID, let undoID = write.undoOperationID,
              let old = source(for: from.origin), let new = source(for: to) else { update(unitID, index) { $0.undo = .failed("unknown task") }; return }
        do {
            let current = try await withRetries { try await new.read(to, originID: made) }
            if write.undoSentAt == nil {
                guard let current else { update(unitID, index) { $0.undo = .failed("deleted") }; return }
                guard write.changedOutside != true, expectedVersion(unitID: unitID, index: index).map({ $0 == current.version }) ?? true else {
                    store.merge(current); update(unitID, index) { $0.undo = .conflict }; return
                }
                update(unitID, index) { $0.undoSentAt = self.now() }
                guard persistError == nil else { store.units[self.index(of: unitID)!].writes[index].undoSentAt = nil; return }
            }
            var back = try await withRetries { try await old.read(from.origin, originID: write.backID ?? from.originID) }
            if back == nil {
                let request = TaskSourceWrite(operationID: undoID, change: .restore(from), origin: from.origin, originID: from.originID, localID: undoID)
                let id = try await withRetries { try await old.apply(request) } ?? from.originID
                update(unitID, index) { $0.backID = id }
                back = try await withRetries { try await old.read(from.origin, originID: id) }
            }
            guard let back else { update(unitID, index) { $0.undo = .failed("ignored by origin") }; return }
            if current != nil { try await withRetries { try await new.discard(to, originID: made, operationID: UUID().uuidString) } }
            var gone = from; gone.origin = to; gone.originID = made
            settle(back, as: write.taskID, instead: gone)
            // What made it here is undone on the one there is now.
            for unit in store.units.indices {
                for index in store.units[unit].writes.indices where store.units[unit].writes[index].isCreate && store.units[unit].writes[index].taskID == write.taskID && store.units[unit].writes[index].originID == from.originID {
                    store.units[unit].writes[index].originID = back.originID
                }
            }
            update(unitID, index) { $0.undo = .undone }
        } catch { undoStop(unitID, index, error) }
    }

    /// `read` takes the local id and the place of `gone`, also when a reading had already brought it under another one.
    @discardableResult private func settle(_ read: TaskItem, as id: String, instead gone: TaskItem) -> TaskItem {
        let before = store.item(id: id) ?? gone
        store.items.removeAll { $0.id == id || $0.origin == gone.origin && $0.originID == gone.originID || $0.origin == read.origin && $0.originID == read.originID }
        var item = read; item.id = id; item.postponedCount = before.postponedCount
        if item.link == nil { item.keptLink = gone.link }
        store.items.append(item); store.resolveParents()
        store.ownVersions[id] = item.version
        return item
    }
}
