import Foundation

public struct HistoryPatch: Sendable {
    public var objective: String?
    public var note: String?
    public var kind: String?
    public var elapsedMs: Double?
    public init(objective: String? = nil, note: String? = nil, kind: String? = nil, elapsedMs: Double? = nil) {
        self.objective = objective; self.note = note; self.kind = kind; self.elapsedMs = elapsedMs
    }
}
public struct HistoryChange: Sendable {
    public enum Operation: String, Sendable { case edit, delete, restore }
    public let operation: Operation
    public let before: SessionRecord?
    public let after: SessionRecord?
    public let segmentIndex: Int?
}
public struct HistoryReceipt: Sendable {
    public let change: HistoryChange
    let position: Int
    let ownerID: ObjectIdentifier
}
public protocol SessionHistoryCommands: AnyObject {
    @discardableResult func register(_ work: ManualWork) throws -> HistoryReceipt
    @discardableResult func edit(id: String, patch: HistoryPatch) throws -> HistoryReceipt
    @discardableResult func edit(id: String, patch: HistoryPatch, expected: SessionRecord?) throws -> HistoryReceipt
    @discardableResult func delete(id: String) throws -> HistoryReceipt
    @discardableResult func undo(_ receipt: HistoryReceipt) throws -> HistoryReceipt
    @discardableResult func correctTime(expected: SessionRecord, index: Int, start: Date, end: Date?) throws -> HistoryReceipt
    @discardableResult func editSegment(id: String, index: Int, expected: SessionRecord,
        start: String, end: String, objective: String) throws -> HistoryReceipt
    @discardableResult func deleteSegment(id: String, index: Int, expected: SessionRecord) throws -> HistoryReceipt
}
public enum HistoryFailure: Error { case unavailable, invalidFields, conflict, foreignOwner }
public func makeSessionHistory(reading: any SessionsReading,
    changed: @escaping (HistoryChange) -> Void = { _ in }) throws -> any SessionHistoryCommands {
    guard let owner = reading as? ActiveSessions else { throw HistoryFailure.foreignOwner }
    return HistoryCommands(owner: owner, changed: changed)
}
