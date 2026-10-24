import Foundation

extension CompatibleDocument {
    public func historyJournal() -> any SessionHistoryJournal { DurableHistoryJournal(document: self) }
}

struct DurableHistoryJournal: SessionHistoryJournal {
    let document: CompatibleDocument
    func pendingHistoryMutations() throws -> [SessionHistoryMutation] {
        try document.read(HistoryJournal.read)
    }
    func acknowledgeHistoryMutation(id: String) throws {
        try document.transaction { next in
            var pending = try HistoryJournal.read(next)
            guard pending.contains(where: { $0.id == id }) else { return }
            guard pending.first?.id == id else { throw HistoryPersistenceFailure.outOfOrderAcknowledgement }
            pending.removeFirst()
            try HistoryJournal.write(pending, into: &next)
        }
    }
}
