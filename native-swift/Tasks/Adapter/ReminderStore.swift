import Foundation

/// A reminder as plain values. `priority` is Deep Work's: 1 (most urgent) … 4 (none).
struct Reminder: Equatable {
    /// Empty until it is saved.
    var id = ""
    var title: String
    var notes: String?
    var due: TaskDue?
    var priority = 4
    var completed = false
    var completedAt: Date?
    var modified = Date(timeIntervalSince1970: 0)
    /// `TaskRepeat.yearly`, any other text for another repetition, nil for none.
    var repeats: String?
}

/// What `RemindersSource` needs from Apple Reminders: EventKit in the app, a list in memory in the checks.
protocol ReminderStore: AnyObject {
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void)
    /// Finds the list or creates it in the default account (so Siri's «Añade X a Deep Work» finds it); throws with the
    /// reason when there is no access or no account.
    func list(named name: String) throws -> String
    /// nil: Reminders did not answer.
    func reminders(in list: String) async -> [Reminder]?
    func reminder(_ id: String) throws -> Reminder?
    /// Saves a new one (empty id) in `listName`, or the changed fields of an existing one; returns its id.
    @discardableResult func save(_ reminder: Reminder, in listName: String) throws -> String
    func remove(_ id: String) throws
}
