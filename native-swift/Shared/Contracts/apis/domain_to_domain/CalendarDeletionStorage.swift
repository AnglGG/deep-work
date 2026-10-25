import Foundation

// Capability for the legacy compensation queue only; never grants document access.
public protocol CalendarDeletionStorage: AnyObject {
    func loadDeletions() throws -> [StoredValue]
    func saveDeletions(_ values: [StoredValue]) throws
}
