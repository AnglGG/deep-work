import Foundation

extension EventKitCalendarService {
    public func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        let (store, current) = try validatedSave(fields, replacing: expected)
        return try store.save(fields, replacing: current)
    }
    public var savesInBackground: Bool { (try? queueableBackend())?.savesInBackground ?? false }
    /// Same validation as `save` on the caller's thread; only the backend's request waits for the answer.
    public func saveInBackground(_ fields: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        do {
            let (store, current) = try validatedSave(fields, replacing: expected)
            store.saveInBackground(fields, replacing: current, completion: completion)
        } catch { DispatchQueue.main.async { completion(.failure(error)) } }
    }
    /// Same validation as `save`; the event reads at once (nil: the store creates only synchronously, use `save`).
    public func createInBackground(_ fields: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent? {
        let (store, _) = try validatedSave(fields, replacing: nil, queueable: true)
        return try store.createInBackground(fields, completion: completion)
    }
    /// Same revalidation as `delete`; false: the store deletes only synchronously, use `delete`.
    public func deleteInBackground(_ expected: CalendarEvent, completion: @escaping (Error?) -> Void) throws -> Bool {
        let store = try queueableBackend()
        guard store.savesInBackground else { return false }
        let current = try revalidated(expected, store: store)
        guard !current.recurrent || store.editsOccurrences else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        try store.deleteInBackground(current, completion: completion)
        return true
    }
    func validatedSave(_ fields: CalendarEvent, replacing expected: CalendarEvent?, queueable: Bool = false) throws -> (any CalendarBackend, CalendarEvent?) {
        guard let start = CalendarDates.parse(fields.start), let end = CalendarDates.parse(fields.end), end >= start,
              fields.title.count <= 180, !fields.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CalendarFailure.invalid("Título o intervalo no válido.")
        }
        let store = queueable ? try queueableBackend() : try backend()
        guard try store.calendars().contains(where: { $0.id == fields.calendarID && $0.writable }) else {
            throw CalendarFailure.unavailable("El calendario no existe o no permite cambios.")
        }
        return (store, try expected.map { try revalidated($0, store: store) })
    }
    public func delete(_ expected: CalendarEvent) throws {
        let store = try backend(), current = try revalidated(expected, store: store)
        guard !current.recurrent || store.editsOccurrences else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        try store.delete(current)
    }
    func revalidated(_ expected: CalendarEvent, store: any CalendarBackend) throws -> CalendarEvent {
        guard let start = CalendarDates.parse(expected.start), let end = CalendarDates.parse(expected.end) else {
            throw CalendarFailure.invalid("Intervalo no válido.")
        }
        let events = try store.read(start: start.addingTimeInterval(-1), end: max(end,start.addingTimeInterval(1)).addingTimeInterval(1), calendarIDs: [expected.calendarID])
        guard var current = events.first(where: { $0.calendarID == expected.calendarID && $0.occurrenceKey == expected.occurrenceKey }),
              current.fingerprint == expected.fingerprint else { throw CalendarFailure.conflict("Conflicto: la ocurrencia cambió. Revísala antes de editar.") }
        // Own events may carry guests: Google sends them the change. Foreign events stay read-only.
        guard current.ownedEditable else { throw CalendarFailure.invalid("Solo lectura: evento ajeno.") }
        // Google does not say that a video call is on its way: only who asked for it knows.
        if current.meetURL.isEmpty { current.addMeet = expected.addMeet }
        return current
    }
    public var editsOccurrences: Bool { (try? backend())?.editsOccurrences ?? false }
    public func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        let store = try backend(), current = try revalidated(occurrence, store: store)
        guard current.recurrent else { return try store.save(fields, replacing: current) }
        return try store.saveSeries(fields, occurrence: current, scope: scope)
    }
    public func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws {
        let store = try backend(), current = try revalidated(occurrence, store: store)
        guard current.recurrent else { return try store.delete(current) }
        try store.deleteSeries(current, scope: scope)
    }
    public func saveSeriesInBackground(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope,
                                       completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> Bool {
        let store = try backend()
        guard store.savesInBackground else { return false }
        let current = try revalidated(occurrence, store: store)
        guard current.recurrent else {
            store.saveInBackground(fields, replacing: current, completion: completion)
            return true
        }
        return try store.saveSeriesInBackground(fields, occurrence: current, scope: scope, completion: completion)
    }
    public func deleteSeriesInBackground(_ occurrence: CalendarEvent, scope: CalendarScope,
                                         completion: @escaping (Error?) -> Void) throws -> Bool {
        let store = try backend()
        guard store.savesInBackground else { return false }
        let current = try revalidated(occurrence, store: store)
        guard current.recurrent else {
            try store.deleteInBackground(current, completion: completion)
            return true
        }
        return try store.deleteSeriesInBackground(current, scope: scope, completion: completion)
    }
    public func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope> { (try? backend())?.held(occurrence, to: fields) ?? [] }
    public func syncNow(force: Bool) { (try? backend())?.syncNow(force: force) }
    public func setForeground(_ foreground: Bool) { (try? backend())?.setForeground(foreground) }
}
