import Foundation

extension CompatibleDocument {
    public func calendarDeletions() -> any CalendarDeletionStorage { CalendarDeletionStore(self) }
}
