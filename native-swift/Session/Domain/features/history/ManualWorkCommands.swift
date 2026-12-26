import Foundation

extension HistoryCommands {
    func register(_ work: ManualWork) throws -> HistoryReceipt {
        guard !work.id.isEmpty, ["deep", "shallow"].contains(work.kind),
              !work.objective.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, work.objective.count <= 180,
              let a = SessionTime.milliseconds(work.start), let b = SessionTime.milliseconds(work.end),
              b > a, b <= owner.clock.now, b-a <= 1440*60000,
              work.elapsedMs.isFinite, work.elapsedMs > 0, work.elapsedMs <= b-a else { throw ManualWorkFailure.invalid }
        let record = SessionRecord(source: "manual", id: work.id, objective: work.objective, kind: work.kind, mode: "timer",
            targetMs: b-a, elapsedMs: work.elapsedMs, checkpointAt: nil,
            segments: [SessionSegment(start: SessionTime.stamp(a), end: SessionTime.stamp(b), elapsedMs: work.elapsedMs)],
            since: nil, startedAt: SessionTime.stamp(a), phase: "finished", audioPaused: true,
            endedAt: SessionTime.stamp(b), result: nil, quality: nil, interruptions: nil, segmentBoundary: nil, calendarSync: work.calendar)
        if let existing = owner.saved.first(where: { $0.id == work.id }) {
            guard existing.source == "manual", existing.objective == record.objective, existing.kind == record.kind,
                  existing.startedAt == record.startedAt, existing.endedAt == record.endedAt,
                  existing.elapsedMs == record.elapsedMs, existing.targetMs == record.targetMs,
                  existing.segments?.count == 1, existing.segments?[0].removed != true,
                  existing.segments?[0].start == record.startedAt, existing.segments?[0].end == record.endedAt,
                  existing.segments?[0].elapsedMs == record.elapsedMs else { throw ManualWorkFailure.conflict }
            return HistoryReceipt(change: HistoryChange(operation: .restore, before: nil, after: existing, segmentIndex: nil),
                position: owner.saved.firstIndex(where: { $0.id == work.id })!, ownerID: ObjectIdentifier(owner))
        }
        try owner.historyTransaction(operation: .edit, recordID: work.id, before: nil, manual: true) {
            guard owner.active?.id != work.id else { throw ManualWorkFailure.conflict }
            try validateManualOverlap(start: a, end: b)
            owner.saved.insert(record, at: 0)
        }
        let change = HistoryChange(operation: .restore, before: nil, after: record, segmentIndex: nil)
        changed(change)
        return HistoryReceipt(change: change, position: 0, ownerID: ObjectIdentifier(owner))
    }
    func validateManualOverlap(start: Double, end: Double, excluding id: String? = nil) throws {
        for record in owner.saved + (owner.active.map { [$0] } ?? []) where record.id != id {
            if let segments = record.segments {
                for segment in segments where segment.removed != true {
                    if let a = SessionTime.milliseconds(segment.start),
                       let b = SessionTime.milliseconds(segment.end) ?? (record.phase == "running" ? owner.clock.now : SessionTime.milliseconds(segment.provisionalEnd)),
                       a < end, b > start { throw ManualWorkFailure.overlap }
                }
            } else if let a = SessionTime.milliseconds(record.startedAt),
                      let b = SessionTime.milliseconds(record.endedAt) ?? (record.phase == "running" ? owner.clock.now : nil),
                      a < end, b > start { throw ManualWorkFailure.overlap }
        }
    }
    func undoRegistration(_ receipt: HistoryReceipt) throws -> HistoryReceipt {
        guard let after = receipt.change.after, let index = owner.saved.firstIndex(where: { $0.id == after.id }),
              HistoryComparison.same(owner.saved[index], after) else { throw HistoryFailure.conflict }
        return try commit(index: index, after: nil, operation: .delete)
    }
}
