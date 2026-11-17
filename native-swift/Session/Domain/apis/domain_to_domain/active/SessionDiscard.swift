import Foundation

/// «Eliminar» on a running or paused session: it leaves without a trace (no record, no history entry, no calendar
/// write, so no time anywhere), and the receipt brings it back verbatim.
public struct SessionDiscardReceipt: Sendable {
    /// The session as it was, kept whole: restoring it is the same record, so a paused one keeps its exact elapsed time
    /// and a running one keeps counting from the same start, as if it had never been discarded.
    public let record: SessionRecord
}
public protocol SessionDiscardCommands: AnyObject {
    func discard() throws -> SessionDiscardReceipt
    /// Fails when another session started meanwhile or the record already exists.
    func restore(_ receipt: SessionDiscardReceipt) throws
}
public func sessionDiscard(for reading: any SessionsReading) -> (any SessionDiscardCommands)? {
    reading as? ActiveSessions
}
