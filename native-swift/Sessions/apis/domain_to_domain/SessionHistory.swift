import Foundation

public protocol SessionHistoryCommands: AnyObject {
    func undoFinish(recordID: String) throws
    func updateNote(recordID: String, note: String) throws
}
