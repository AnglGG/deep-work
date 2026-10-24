import Foundation

extension ActiveSessions {
    // History supplies its validated edit. No callback or external effect runs inside this transaction.
    @discardableResult
    func historyTransaction(id: String = UUID().uuidString,
                            operation: SessionHistoryMutation.Operation, recordID: String, before: SessionRecord?,
                            segmentIndex: Int? = nil, change: () throws -> Void) throws -> SessionHistoryMutation {
        guard let durable = storage as? any SessionHistoryStorage else {
            throw HistoryPersistenceFailure.durableStorageRequired
        }
        let previous = archive()
        do {
            try change()
            let after = saved.first { $0.id == recordID }
            let mutation = SessionHistoryMutation(id: id, operation: operation, before: before,
                                                 after: after, segmentIndex: segmentIndex)
            try durable.commitHistory(archive(), mutation: mutation)
            return mutation
        } catch {
            configuration = previous.configuration
            active = previous.active
            saved = previous.records
            throw error
        }
    }
}
