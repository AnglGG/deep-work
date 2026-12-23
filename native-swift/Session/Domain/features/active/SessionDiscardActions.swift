import Foundation

extension ActiveSessions: SessionDiscardCommands {
    func discard() throws -> SessionDiscardReceipt {
        guard let record = active else { throw SessionFailure.invalidTransition }
        // A plain transaction, not the history journal: nothing is recorded, nothing reaches the calendar.
        try transaction { active = nil }
        lastTickAt = nil
        return SessionDiscardReceipt(record: record, at: clock.now)
    }
    func restore(_ receipt: SessionDiscardReceipt) throws {
        guard active == nil, !saved.contains(where: { $0.id == receipt.record.id }) else { throw SessionFailure.invalidTransition }
        var record = receipt.record
        if clock.now - receipt.at > SessionDiscardReceipt.atOnce { SessionTime.pause(&record, at: receipt.at) }
        try transaction { active = record }
    }
}
