import Foundation

extension ActiveSessions {
    func undoFinish(recordID: String) throws {
        guard active == nil, let index = saved.firstIndex(where: { $0.id == recordID })
        else { throw SessionFailure.invalidTransition }
        try transaction {
            var record = saved.remove(at: index)
            materializeLegacySegments(&record)
            record.phase = "paused"
            record.since = nil
            record.endedAt = nil
            record.segmentBoundary = true
            record.reviewDraft = record.result ?? ""
            active = record
        }
    }
    func updateNote(recordID: String, note: String) throws {
        guard let index = saved.firstIndex(where: { $0.id == recordID })
        else { throw SessionFailure.invalidTransition }
        try transaction { saved[index].result = note.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
