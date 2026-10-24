import Foundation

public protocol SessionCompletionCommands: AnyObject {
    func undoFinish(recordID: String) throws
    func updateNote(recordID: String, note: String) throws
}
