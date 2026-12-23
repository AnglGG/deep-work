import Foundation

/// Google calendars through the API (the only writer); other accounts stay readable through
/// EventKit. EventKit copies of the connected Google account are hidden so nothing shows twice,
/// and their ids stay as aliases of the Google calendars, so saved settings and the session
/// ledger keep working without rewriting them (events match by iCalUID).
/// Stable account identity of a calendar's source (titles such as "Google" repeat across accounts).
public protocol CalendarSourceIdentifying {
    func sourceIdentifier(calendarID: String) -> String?
}

final class CombinedCalendarBackend: CalendarBackend {
    let google: GoogleCalendarBackend, local: (any CalendarBackend)?
    var onChange: () -> Void = {} {
        didSet {
            google.onChange = onChange
            local?.onChange = { [weak self] in self?.invalidateLocalCache(); self?.onChange() }
        }
    }
    init(google: GoogleCalendarBackend, local: (any CalendarBackend)?) {
        self.google = google; self.local = local
    }
    /// Google id → previous EventKit id of the same calendar (same account and title).
    var aliases: [String: String] = [:]
    var others: [CalendarOption] = []
    /// Cached combined calendar options keyed by the remote list + local change revision, so repeated `render()`
    /// calls do not hit EventKit IPC on every frame.
    private var cachedRemoteKey: [String] = []
    private var cachedLocal: [CalendarOption]?
    private var cachedOptions: [CalendarOption]?

    private func invalidateLocalCache() { cachedLocal = nil; cachedOptions = nil }

    func calendars() throws -> [CalendarOption] {
        let remote = try google.calendars(), account = google.session.account
        let remoteKey = remote.map { "\($0.id)|\($0.title)|\($0.writable)|\($0.isDefault)" } + [account]
        if let cachedOptions, cachedRemoteKey == remoteKey, cachedLocal != nil {
            return cachedOptions
        }
        let all = cachedLocal ?? ((try? local?.calendars()) ?? [])
        cachedLocal = all
        // EventKit names the account's source freely ("Google", "Gmail", the address); its primary
        // calendar is titled with the address, which identifies the source that mirrors this account.
        let identity = local as? CalendarSourceIdentifying
        func sourceKey(_ option: CalendarOption) -> String { identity?.sourceIdentifier(calendarID: option.id) ?? option.source }
        let mirrored = Set(all.filter { !account.isEmpty && ($0.source == account || $0.title == account) }.map(sourceKey))
        let copies = all.filter { mirrored.contains(sourceKey($0)) }
        if !account.isEmpty {
            aliases = [:]
            for calendar in remote {
                if let copy = copies.first(where: { $0.title == calendar.title }) { aliases[calendar.id] = copy.id }
            }
        }
        others = all.filter { !mirrored.contains(sourceKey($0)) }.map {
            CalendarOption(id: $0.id, title: $0.title, source: $0.source, writable: false, isDefault: false)
        }
        let combined = remote.map { CalendarOption(id: aliases[$0.id] ?? $0.id, title: $0.title, source: $0.source, writable: $0.writable, isDefault: $0.isDefault) } + others
        cachedRemoteKey = remoteKey
        cachedOptions = combined
        return combined
    }
    func googleID(_ id: String) throws -> String? {
        if aliases.isEmpty && others.isEmpty { _ = try calendars() }
        if let found = aliases.first(where: { $0.value == id }) { return found.key }
        return try google.calendars().contains { $0.id == id } ? id : nil
    }
    func shown(_ event: CalendarEvent) -> CalendarEvent {
        var value = event; value.calendarID = aliases[event.calendarID] ?? event.calendarID; return value
    }
    func remote(_ event: CalendarEvent) throws -> CalendarEvent {
        guard let id = try googleID(event.calendarID) else { throw CalendarFailure.unavailable("Ese calendario es de solo lectura en Deep Work.") }
        var value = event; value.calendarID = id; return value
    }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        var own: [String] = [], other: [String] = []
        for id in calendarIDs { if let mapped = try googleID(id) { own.append(mapped) } else { other.append(id) } }
        let rest = other.isEmpty ? [] : ((try? local?.read(start: start, end: end, calendarIDs: other)) ?? []).map { event -> CalendarEvent in
            var value = event; value.editable = false; return value
        }
        return try google.read(start: start, end: end, calendarIDs: own).map(shown) + rest
    }
    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        shown(try google.save(try remote(value), replacing: try expected.map(remote)))
    }
    func delete(_ value: CalendarEvent) throws { try google.delete(try remote(value)) }
    var editsOccurrences: Bool { true }
    var savesInBackground: Bool { google.savesInBackground }
    func saveInBackground(_ value: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        do {
            let target = try remote(value), previous = try expected.map(remote)
            google.saveInBackground(target, replacing: previous) { [self] result in completion(result.map(shown)) }
        } catch { DispatchQueue.main.async { completion(.failure(error)) } }
    }
    func createInBackground(_ value: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent? {
        shown(try google.createShown(try remote(value)) { [self] result in completion(result.map(shown)) })
    }
    func deleteInBackground(_ value: CalendarEvent, completion: @escaping (Error?) -> Void) throws {
        google.deleteShown(try remote(value), completion: completion)
    }
    var refreshing: Bool { google.refreshing }
    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        shown(try google.saveSeries(try remote(fields), occurrence: try remote(occurrence), scope: scope))
    }
    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws { try google.deleteSeries(try remote(occurrence), scope: scope) }
    func saveSeriesInBackground(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope,
                                completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> Bool {
        let target = try remote(fields), occ = try remote(occurrence)
        return try google.saveSeriesInBackground(target, occurrence: occ, scope: scope) { [self] result in
            completion(result.map(shown))
        }
    }
    func deleteSeriesInBackground(_ occurrence: CalendarEvent, scope: CalendarScope,
                                  completion: @escaping (Error?) -> Void) throws -> Bool {
        try google.deleteSeriesInBackground(try remote(occurrence), scope: scope, completion: completion)
    }
    var refusals: [CalendarRefusal] { google.refusals }
    func keepRefusal(_ id: String, for orders: [String]) { google.keepRefusal(id, for: orders) }
    func syncNow(force: Bool) { google.syncNow(force: force) }
    func setForeground(_ foreground: Bool) { google.setForeground(foreground) }
}
