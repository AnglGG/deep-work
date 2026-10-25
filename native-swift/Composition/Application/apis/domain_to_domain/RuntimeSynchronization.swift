import Foundation
import Sessions
import CalendarDomain
import Contracts
import Infrastructure

/// All calls, including service callbacks, run on the main executor. Reentry only wakes another pass.
public final class RuntimeSynchronization {
    let reading: any SessionsReading
    let calendar: CalendarController
    let journal: any SessionHistoryJournal
    let document: CompatibleDocument
    let lock = NSRecursiveLock()
    var draining = false
    public init(reading: any SessionsReading, calendar: CalendarController, journal: any SessionHistoryJournal, document: CompatibleDocument) {
        self.reading = reading; self.calendar = calendar; self.journal = journal; self.document = document
    }
    public func drainHistory() throws {
        lock.lock(); defer { lock.unlock() }
        for mutation in try journal.pendingHistoryMutations() {
            try calendar.reconcileHistoryMutation(mutation)
            try journal.acknowledgeHistoryMutation(id: mutation.id)
        }
    }
    public func synchronize() throws {
        lock.lock(); defer { lock.unlock() }
        guard !draining else { return }
        draining = true
        defer { draining = false }
        // No external effect until all local reconciliations have durably ACKed.
        try drainHistory()
        // Replay lifecycle after a crash as well: written fingerprints avoid redundant effects.
        let receipts = try document.pendingSessionEffects()
        let ids = Set(receipts.map(\.id))
        let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? [])
        let intents = records.filter { ids.contains($0.id) }.flatMap { record in
            (record.segments ?? []).enumerated().compactMap { index, segment -> CalendarSessionIntent? in
                guard segment.removed != true else { return nil }
                return CalendarSessionIntent(sessionID: record.id, segmentIndex: index, objective: record.objective,
                    start: segment.start, end: segment.end, elapsedMs: segment.elapsedMs)
            }
        }
        try calendar.reconcile(intents)
        for receipt in receipts { try document.acknowledgeSessionEffect(receipt) }
    }
}
