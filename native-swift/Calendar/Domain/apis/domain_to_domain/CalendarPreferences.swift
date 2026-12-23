import Foundation

extension CalendarController {
    /// Reading the settings panel never requests permission or enables synchronization.
    public func settingsCalendars() throws -> [CalendarOption] {
        guard permission == .fullAccess else { return [] }
        calendars = try service.calendars()
        return calendars
    }
    public func saveSettings(enabled: Bool, destination: String, visibleIDs: [String]) throws {
        var visibleIDs = visibleIDs
        if enabled {
            guard permission == .fullAccess else { throw CalendarFailure.permission }
            let available = try settingsCalendars()
            guard available.contains(where: { $0.id == destination && $0.writable }) else {
                throw CalendarFailure.unavailable("Elige un calendario editable como destino de escritura.")
            }
        }
        // He has just chosen among the ones there are: ids that nobody can name any more would keep every day from being a whole one.
        let lost = visibleIDs.filter { id in !calendars.contains { $0.id == id } }
        if enabled, !lost.isEmpty, service.missing(lost) == .unavailable { visibleIDs.removeAll(where: lost.contains) }
        try configure(enabled: enabled, destination: destination, visibleIDs: visibleIDs)
    }
}
