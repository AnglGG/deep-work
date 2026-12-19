import Foundation

public protocol SessionCompletionCommands: AnyObject {
    func extend(recordID: String, minutes: Int) throws
    func undoFinish(recordID: String) throws
    func updateNote(recordID: String, note: String) throws
    func editActive(recordID: String, objective: String, kind: String, note: String) throws
    /// «+15 min»: the open timer (or its overtime) gets `minutes` more.
    func addTime(minutes: Int) throws
}

extension SessionCompletionCommands {
    public func addTime(minutes: Int) throws { throw SessionFailure.invalidTransition }
}
