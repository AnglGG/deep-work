import Foundation

extension CalendarController {
    /// Reading the settings panel never requests permission or enables synchronization.
    public func settingsCalendars() throws -> [CalendarOption] {
        guard permission == .fullAccess else { return [] }
        calendars = try service.calendars()
        return calendars
    }
    /// Which of these are not in the list and may be back. Not one that is there by another id, whose tick has the last word, nor one that
    /// nobody can name any more: it would keep every day from being a whole one.
    public func absent(_ ids: [String]) -> [String] {
        ids.filter { id in !calendars.contains { $0.id == id } && service.current(id) == id && service.missing([id]) != .unavailable }
    }
    public func saveSettings(enabled: Bool, destination: String, visibleIDs: [String]) throws {
        var visibleIDs = visibleIDs, destination = destination
        if enabled {
            guard permission == .fullAccess else { throw CalendarFailure.permission }
            let available = try settingsCalendars()
            destination = service.current(destination)
            guard available.contains(where: { $0.id == destination && $0.writable }) else {
                throw CalendarFailure.unavailable("Elige un calendario editable como destino de escritura.")
            }
        }
        // Of the ones that are not there, those that may be back stay: an account may not have loaded yet.
        if enabled { visibleIDs = visibleIDs.filter { id in calendars.contains { $0.id == id } } + absent(visibleIDs) }
        try configure(enabled: enabled, destination: destination, visibleIDs: visibleIDs)
    }
}
