import Foundation

public protocol SessionCompletionCommands: AnyObject {
    func extend(recordID: String, minutes: Int) throws
    func undoFinish(recordID: String) throws
    func updateNote(recordID: String, note: String) throws
    func editActive(recordID: String, objective: String, kind: String, note: String) throws
}
