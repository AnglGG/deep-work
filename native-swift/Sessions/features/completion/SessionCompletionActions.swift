import Foundation

extension ActiveSessions {
    func undoFinish(recordID: String) throws {
        guard active == nil, let index = saved.firstIndex(where: { $0.id == recordID })
        else { throw SessionFailure.invalidTransition }
        try transaction {
            var record = saved.remove(at: index)
            record.phase = "paused"
            record.since = nil
            record.endedAt = nil
            record.segmentBoundary = true
            active = record
        }
    }
    func updateNote(recordID: String, note: String) throws {
        guard let index = saved.firstIndex(where: { $0.id == recordID })
        else { throw SessionFailure.invalidTransition }
        try transaction { saved[index].result = note.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
