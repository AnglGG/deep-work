import Foundation
import Sessions
import Contracts

public final class RuntimeCommands: SessionCommands, SessionCompletionCommands, SessionPreparedCommands, SessionLifecycleCommands, SessionDiscardCommands {
    let owner: any SessionsAPI
    public var changed: () -> Void = {}
    public var sound: (SessionSoundIntent) -> Void = { _ in }
    public init(owner: any SessionsAPI) { self.owner = owner }
    func commit(_ action: () throws -> Void, intent: SessionSoundIntent? = nil) throws {
        try action()
        // Publish confirmed identity and phase before sound effects run.
        changed()
        if let intent { sound(intent) }
    }
    public func configure(_ value: SessionConfiguration) throws { try commit { try owner.configure(value) } }
    public func start(objective: String) throws {
        try commit({ try owner.start(objective: objective) }, intent: .prepare); sound(.play)
    }
    public func startPrepared(_ value: PreparedSession) throws {
        guard let prepared = sessionPreparation(for: owner) else { throw SessionFailure.invalidTransition }
        try commit({ try prepared.startPrepared(value) }, intent: .prepare); sound(.play)
    }
    public func pause() throws { try commit({ try owner.pause() }, intent: .pause) }
    public func resume() throws {
        try commit { try owner.resume() }
        if owner.snapshot().active?.audioPaused != true { sound(.play) }
    }
    public func finish() throws { try commit({ try owner.finish() }, intent: .finish) }
    public func checkpoint() throws { try commit { try owner.checkpoint() } }
    public func tick() throws {
        let before = owner.snapshot().active
        try owner.tick()
        if before != owner.snapshot().active { changed() }
        if before != nil && owner.snapshot().active == nil { sound(.finish) }
    }
    public func extend(recordID: String, minutes: Int) throws {
        try owner.extend(recordID: recordID, minutes: minutes)
        changed()
        sound(.prepare)
        if owner.snapshot().active?.audioPaused != true { sound(.play) }
    }
    public func undoFinish(recordID: String) throws { try commit { try owner.undoFinish(recordID: recordID) } }
    public func addTime(minutes: Int) throws { try commit { try owner.addTime(minutes: minutes) } }
    public func retarget(endAtMs: Double?, objective: String?) throws { try commit { try owner.retarget(endAtMs: endAtMs, objective: objective) } }
    public func updateNote(recordID: String, note: String) throws {
        try commit { try owner.updateNote(recordID: recordID, note: note) }
    }
    public func editActive(recordID: String, objective: String, kind: String, note: String) throws {
        try commit { try owner.editActive(recordID: recordID, objective: objective, kind: kind, note: note) }
    }
    public func suspend() throws {
        guard let lifecycle = sessionLifecycle(for: owner) else { throw SessionFailure.invalidTransition }
        let active = owner.snapshot().active != nil
        try commit { try lifecycle.suspend() }
        sound(active && owner.snapshot().active == nil ? .finish : .pause)
    }
    /// «Eliminar»: the session goes without a record; its audio stops as on a pause (no end chime: nothing ended).
    public func discard() throws -> SessionDiscardReceipt {
        guard let discard = sessionDiscard(for: owner) else { throw SessionFailure.invalidTransition }
        var receipt: SessionDiscardReceipt?
        try commit({ receipt = try discard.discard() }, intent: .pause)
        return receipt!
    }
    /// «Deshacer»: the same record again; a running one resumes its audio.
    public func restore(_ receipt: SessionDiscardReceipt) throws {
        guard let discard = sessionDiscard(for: owner) else { throw SessionFailure.invalidTransition }
        try commit { try discard.restore(receipt) }
        if let active = owner.snapshot().active, active.phase == "running", !active.audioPaused { sound(.play) }
    }
    public func recoverReview() throws {
        guard let lifecycle = sessionLifecycle(for: owner) else { throw SessionFailure.invalidTransition }
        try commit { try lifecycle.recoverReview() }
    }
}
