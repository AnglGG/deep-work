import Foundation

extension CalendarController {
    /// Reading the settings panel never requests permission or enables synchronization.
    public func settingsCalendars() throws -> [CalendarOption] {
        guard permission == .fullAccess else { return [] }
        calendars = try service.calendars()
        return calendars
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
        // He has just chosen among the ones there are: ids of calendars that are gone, or that nobody can name any more, would keep the
        // notice there for good. One by one: those that macOS only withholds come back with its permission.
        if enabled {
            visibleIDs = Set(visibleIDs.map(service.current)).filter { id in
                calendars.contains { $0.id == id } || [.silent, .withheld].contains(service.missing([id]))
            }.sorted()
        }
        try configure(enabled: enabled, destination: destination, visibleIDs: visibleIDs)
    }
}
