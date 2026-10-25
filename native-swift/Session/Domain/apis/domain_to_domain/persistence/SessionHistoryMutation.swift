import Foundation

// Neutral durable intent. Sessions owns records; Calendar owns reconciliation policy.
public struct SessionHistoryMutation: Codable, Equatable, Sendable {
    public enum Operation: String, Codable, Sendable { case edit, delete, undo, editSegment, deleteSegment }
    public let id: String
    public let operation: Operation
    public let before: SessionRecord?
    public let after: SessionRecord?
    public let segmentIndex: Int?
    public init(id: String = UUID().uuidString, operation: Operation, before: SessionRecord?,
                after: SessionRecord?, segmentIndex: Int? = nil) {
        self.id = id
        self.operation = operation
        self.before = before
        self.after = after
        self.segmentIndex = segmentIndex
    }
}
public enum HistoryPersistenceFailure: Error {
    case durableStorageRequired, invalidMutation, conflictingMutationID, staleRecord, outOfOrderAcknowledgement
}
public protocol SessionHistoryStorage: SessionStorage {
    // expectedBefore is the persisted precondition, distinct from a recovered logical snapshot.
    func commitHistory(_ archive: SessionsArchive, mutation: SessionHistoryMutation,
                       expectedBefore: SessionRecord?) throws
}
public extension SessionHistoryStorage {
    func commitHistory(_ archive: SessionsArchive, mutation: SessionHistoryMutation) throws {
        try commitHistory(archive, mutation: mutation, expectedBefore: mutation.before)
    }
}
// Only composition/Calendar receives this port; history commands cannot acknowledge effects.
public protocol SessionHistoryJournal {
    func pendingHistoryMutations() throws -> [SessionHistoryMutation]
    // Caller must have confirmed durable reconciliation, including any Calendar compensation.
    func acknowledgeHistoryMutation(id: String) throws
}
public protocol SessionRecordExporting {
    func exportSessionRecords(_ records: [SessionRecord]) throws -> Data
}
