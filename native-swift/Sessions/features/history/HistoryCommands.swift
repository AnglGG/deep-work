import Foundation

final class HistoryCommands: SessionHistoryCommands {
    let owner: ActiveSessions
    let changed: (HistoryChange) -> Void
    init(owner: ActiveSessions, changed: @escaping (HistoryChange) -> Void) {
        self.owner = owner; self.changed = changed
    }
    func position(_ id: String) throws -> Int {
        guard let index = owner.saved.firstIndex(where: { $0.id == id }) else { throw HistoryFailure.unavailable }
        return index
    }
    func commit(index: Int, after: SessionRecord?, segment: Int? = nil,
                operation: SessionHistoryMutation.Operation = .edit) throws -> HistoryReceipt {
        let before = index == -1 ? owner.active! : owner.saved[index]
        try owner.historyTransaction(operation: operation, recordID: before.id, before: before, segmentIndex: segment) {
            if index == -1 { owner.active = after }
            else if let after { owner.saved[index] = after } else { owner.saved.remove(at: index) }
        }
        let change = HistoryChange(operation: after == nil ? .delete : .edit,
                                   before: before, after: after, segmentIndex: segment)
        changed(change)
        return HistoryReceipt(change: change, position: index, ownerID: ObjectIdentifier(owner))
    }
    func edit(id: String, patch: HistoryPatch) throws -> HistoryReceipt {
        try edit(id: id, patch: patch, expected: nil)
    }
    func edit(id: String, patch: HistoryPatch, expected: SessionRecord?) throws -> HistoryReceipt {
        let index = try position(id)
        if let expected, !HistoryComparison.same(owner.saved[index], expected) { throw HistoryFailure.conflict }
        var record = owner.saved[index]
        if let kind = patch.kind {
            guard ["deep", "shallow"].contains(kind) else { throw HistoryFailure.invalidFields }
            record.kind = kind
        }
        if let objective = patch.objective { record.objective = String(objective.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180)) }
        if let note = patch.note {
            record.result = note.trimmingCharacters(in: .whitespacesAndNewlines); record.reviewDraft = record.result
        }
        if let elapsed = patch.elapsedMs {
            guard record.segments == nil, elapsed.isFinite, elapsed >= 0, elapsed <= record.targetMs
            else { throw HistoryFailure.invalidFields }
            record.elapsedMs = elapsed
        }
        return try commit(index: index, after: record)
    }
    func delete(id: String) throws -> HistoryReceipt { try commit(index: position(id), after: nil, operation: .delete) }
    func undo(_ receipt: HistoryReceipt) throws -> HistoryReceipt {
        guard receipt.ownerID == ObjectIdentifier(owner) else { throw HistoryFailure.unavailable }
        guard let before = receipt.change.before else { return try undoRegistration(receipt) }
        if receipt.position == -1 { return try undoActive(receipt, before: before) }
        let index = owner.saved.firstIndex(where: { $0.id == before.id })
        var restored = before
        if let expected = receipt.change.after {
            guard let index, HistoryComparison.same(owner.saved[index], expected) else { throw HistoryFailure.conflict }
            // Ledger acknowledgements may have changed while the undo was offered.
            restored.calendarSync = owner.saved[index].calendarSync
            for i in restored.segments?.indices ?? 0..<0 {
                restored.segments?[i].calendarSync = owner.saved[index].segments?[i].calendarSync
            }
        } else if index != nil || owner.active?.id == before.id { throw HistoryFailure.conflict }
        let current = index.map { owner.saved[$0] }
        try owner.historyTransaction(operation: .undo, recordID: before.id, before: current, segmentIndex: receipt.change.segmentIndex) {
            if let index { owner.saved[index] = restored }
            else { owner.saved.insert(restored, at: min(receipt.position, owner.saved.count)) }
        }
        let change = HistoryChange(operation: .restore, before: current,
                                   after: restored, segmentIndex: receipt.change.segmentIndex)
        changed(change)
        return HistoryReceipt(change: change, position: receipt.position, ownerID: ObjectIdentifier(owner))
    }
}
