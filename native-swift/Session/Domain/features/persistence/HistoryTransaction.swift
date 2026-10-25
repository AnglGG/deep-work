import Foundation

extension ActiveSessions {
    // History supplies its validated edit. No callback or external effect runs inside this transaction.
    @discardableResult
    func historyTransaction(id: String = UUID().uuidString,
                            operation: SessionHistoryMutation.Operation, recordID: String, before: SessionRecord?,
                            segmentIndex: Int? = nil, manual: Bool = false, change: () throws -> Void) throws -> SessionHistoryMutation {
        guard let durable = storage as? any SessionHistoryStorage else {
            throw HistoryPersistenceFailure.durableStorageRequired
        }
        let current = active?.id == recordID ? active : saved.first { $0.id == recordID }
        guard current == before else { throw HistoryPersistenceFailure.staleRecord }
        let persisted = try storage.load()
        let expected = persisted.active?.id == recordID ? persisted.active : persisted.records.first { $0.id == recordID }
        let previous = archive()
        do {
            try change()
            let after = active?.id == recordID ? active : saved.first { $0.id == recordID }
            let mutation = SessionHistoryMutation(id: id, operation: operation, before: before,
                                                 after: after, segmentIndex: segmentIndex)
            if manual {
                guard let manualStorage = storage as? any SessionManualWorkStorage else { throw HistoryPersistenceFailure.durableStorageRequired }
                try manualStorage.commitManual(archive(), mutation: mutation, expectedArchive: previous)
            } else { try durable.commitHistory(archive(), mutation: mutation, expectedBefore: expected) }
            return mutation
        } catch {
            configuration = previous.configuration
            active = previous.active
            saved = previous.records
            throw error
        }
    }
}
