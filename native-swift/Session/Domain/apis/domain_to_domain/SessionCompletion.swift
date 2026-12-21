import Foundation

public protocol SessionCompletionCommands: AnyObject {
    func extend(recordID: String, minutes: Int) throws
    func undoFinish(recordID: String) throws
    func updateNote(recordID: String, note: String) throws
    func editActive(recordID: String, objective: String, kind: String, note: String) throws
    /// «+15 min»: the open timer (or its overtime) gets `minutes` more.
    func addTime(minutes: Int) throws
    /// Keeps the open timer's end and/or objective in sync when its calendar block is resized, moved or renamed.
    func retarget(endAtMs: Double?, objective: String?) throws
}

extension SessionCompletionCommands {
    public func addTime(minutes: Int) throws { throw SessionFailure.invalidTransition }
    public func retarget(endAtMs: Double?, objective: String?) throws { throw SessionFailure.invalidTransition }
}
