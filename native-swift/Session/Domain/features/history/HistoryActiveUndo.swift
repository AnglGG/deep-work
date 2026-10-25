import Foundation

extension HistoryCommands {
    func undoActive(_ receipt: HistoryReceipt, before: SessionRecord) throws -> HistoryReceipt {
        guard let current = owner.active, let expected = receipt.change.after,
              HistoryComparison.same(current, expected) else { throw HistoryFailure.conflict }
        var restored = before
        restored.calendarSync = current.calendarSync
        for index in restored.segments?.indices ?? 0..<0 {
            restored.segments?[index].calendarSync = current.segments?[index].calendarSync
        }
        try owner.historyTransaction(operation: .undo, recordID: current.id, before: current,
            segmentIndex: receipt.change.segmentIndex) { owner.active = restored }
        let change = HistoryChange(operation: .restore, before: current, after: restored,
                                   segmentIndex: receipt.change.segmentIndex)
        changed(change)
        return HistoryReceipt(change: change, position: -1, ownerID: ObjectIdentifier(owner))
    }
}
