import Foundation

extension ActiveSessions {
    func extend(recordID: String, minutes: Int) throws {
        guard active == nil, (1...1440).contains(minutes), let index = saved.firstIndex(where: { $0.id == recordID }),
              saved[index].mode == "timer", saved[index].phase == "finished",
              saved[index].elapsedMs + Double(minutes * 60000) <= 86400000 else { throw SessionFailure.invalidTransition }
        try transaction {
            var record = saved.remove(at: index)
            materializeLegacySegments(&record)
            record.deadline = nil
            record.targetMs = record.elapsedMs + Double(minutes * 60000)
            record.endedAt = nil
            record.segmentBoundary = true
            SessionTime.resume(&record, at: clock.now)
            active = record
        }
    }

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
    func editActive(recordID: String, objective: String, kind: String, note: String) throws {
        guard active?.id == recordID, ["deep", "shallow"].contains(kind) else {
            throw SessionFailure.invalidTransition
        }
        try transaction {
            active?.objective = String(objective.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
            active?.kind = kind
            let value = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
            active?.reviewDraft = value
            active?.result = value
        }
    }
}
