import Foundation
import Sessions

public final class RuntimeCommands: SessionCommands, SessionCompletionCommands, SessionPreparedCommands, SessionLifecycleCommands, SessionDiscardCommands {
    let owner: any SessionsAPI
    public var changed: () -> Void = {}
    public init(owner: any SessionsAPI) { self.owner = owner }
    func commit(_ action: () throws -> Void) throws {
        try action()
        changed()
    }
    public func configure(_ value: SessionConfiguration) throws { try commit { try owner.configure(value) } }
    public func start(objective: String) throws {
        try commit { try owner.start(objective: objective) }
    }
    public func startPrepared(_ value: PreparedSession) throws {
        guard let prepared = sessionPreparation(for: owner) else { throw SessionFailure.invalidTransition }
        try commit { try prepared.startPrepared(value) }
    }
    public func pause() throws { try commit { try owner.pause() } }
    public func resume() throws { try commit { try owner.resume() } }
    public func finish() throws { try commit { try owner.finish() } }
    public func checkpoint() throws { try commit { try owner.checkpoint() } }
    public func tick() throws {
        let before = owner.snapshot().active
        try owner.tick()
        if before != owner.snapshot().active { changed() }
    }
    public func undoFinish(recordID: String) throws { try commit { try owner.undoFinish(recordID: recordID) } }
    public func addTime(minutes: Int) throws { try commit { try owner.addTime(minutes: minutes) } }
    public func retarget(endAtMs: Double?, objective: String?) throws { try commit { try owner.retarget(endAtMs: endAtMs, objective: objective) } }
    public func updateNote(recordID: String, note: String) throws {
        try commit { try owner.updateNote(recordID: recordID, note: note) }
    }
    public func suspend() throws {
        guard let lifecycle = sessionLifecycle(for: owner) else { throw SessionFailure.invalidTransition }
        try commit { try lifecycle.suspend() }
    }
    /// «Eliminar»: the session goes without a record.
    public func discard() throws -> SessionDiscardReceipt {
        guard let discard = sessionDiscard(for: owner) else { throw SessionFailure.invalidTransition }
        var receipt: SessionDiscardReceipt?
        try commit { receipt = try discard.discard() }
        return receipt!
    }
    /// «Deshacer»: the same record again.
    public func restore(_ receipt: SessionDiscardReceipt) throws {
        guard let discard = sessionDiscard(for: owner) else { throw SessionFailure.invalidTransition }
        try commit { try discard.restore(receipt) }
    }
    public var cutShort: Double? { sessionLifecycle(for: owner)?.cutShort }
    public func recoverReview() throws {
        guard let lifecycle = sessionLifecycle(for: owner) else { throw SessionFailure.invalidTransition }
        try commit { try lifecycle.recoverReview() }
    }
}
