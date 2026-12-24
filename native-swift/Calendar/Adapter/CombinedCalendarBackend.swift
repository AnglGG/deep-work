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
    /// `names`: where what each id of this Mac is stays, to go on knowing it when macOS does not say.
    init(google: GoogleCalendarBackend, local: (any CalendarBackend)?, names file: URL? = nil) {
        self.google = google; self.local = local; self.file = file
        names = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }
    static let names = "mac-calendar-names.json"
    private let file: URL?
    private static let writing = DispatchQueue(label: "deep-work.mac-calendar-names", qos: .utility)
    /// Id in this Mac → Google's id of the same calendar, or "" when it is of another account. Ids only: no title nor event.
    private var names: [String: String]
    private func remember(_ copies: [CalendarOption]) {
        var now = names
        for copy in copies { now[copy.id] = "" }
        for calendar in others { now[calendar.id] = "" }
        for (google, mac) in aliases {
            // One each: macOS gives another id to an account taken away and put back, and the old one may be of one he has hidden since.
            for (old, id) in now where id == google && old != mac { now[old] = "" }
            now[mac] = google
        }
        guard now != names else { return }
        names = now
        guard let file else { return }
        Self.writing.async {
            guard let data = try? JSONEncoder().encode(now) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let temporary = file.deletingLastPathComponent().appendingPathComponent("." + file.lastPathComponent + ".tmp")
            guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
            if rename(temporary.path, file.path) != 0 { try? FileManager.default.removeItem(at: temporary) }
        }
    }
    /// Google's own ids are addresses: one that is not in the list is gone, whatever macOS says.
    func missing(_ ids: [String]) -> CalendarGap? {
        let ids = ids.filter { !$0.contains("@") }
        guard !ids.isEmpty else { return nil }
        if local?.unlisted == true { return .silent }
        guard cachedLocal?.isEmpty == true else { return nil }
        return ids.contains { names[$0] == nil } ? .unavailable : .withheld
    }
    /// Chosen by Google's id while macOS named none, it goes on being the same one when macOS names it again.
    func current(_ id: String) -> String { aliases[id] ?? id }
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
        // The saved settings may name Google's calendars by their ids in this Mac: without its list yet they would look gone, and the
        // day empty. That is «loading», not «none».
        let all = try cachedLocal ?? local?.calendars() ?? []
        cachedLocal = all
        // EventKit names the account's source freely ("Google", "Gmail", the address); its primary
        // calendar is titled with the address, which identifies the source that mirrors this account.
        let identity = local as? CalendarSourceIdentifying
        func sourceKey(_ option: CalendarOption) -> String { identity?.sourceIdentifier(calendarID: option.id) ?? option.source }
        let mirrored = Set(all.filter { !account.isEmpty && ($0.source == account || $0.title == account) }.map(sourceKey))
        let copies = all.filter { mirrored.contains(sourceKey($0)) }
        if all.isEmpty {
            // Nobody says it now: as they were.
            for (mac, id) in names where !id.isEmpty { aliases[id] = mac }
        } else if !account.isEmpty {
            aliases = [:]
            // Two of one title cannot be told apart, and one may be hidden: neither is paired.
            for calendar in remote where remote.filter({ $0.title == calendar.title }).count == 1 {
                let same = copies.filter { $0.title == calendar.title }
                if same.count == 1 { aliases[calendar.id] = same[0].id }
            }
        }
        others = all.filter { !mirrored.contains(sourceKey($0)) }.map {
            CalendarOption(id: $0.id, title: $0.title, source: $0.source, writable: false, isDefault: false)
        }
        if !all.isEmpty { remember(copies) }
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
        mixed = !other.isEmpty
        // A day of the other accounts never read before is «loading» whole: without them it would pass for one read, with free hours.
        let rest = try other.isEmpty ? [] : (local?.read(start: start, end: end, calendarIDs: other) ?? []).map { event -> CalendarEvent in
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
    var refreshing: Bool { let local = local?.refreshing ?? false; return google.refreshing || local }
    /// The last read had calendars of the other accounts: only then does it matter how theirs are.
    private var mixed = false
    var outdated: String? { mixed ? local?.outdated : nil }
    var lacking: Bool { mixed && local?.lacking ?? false }
    var unlisted: Bool { local?.unlisted ?? false }
    var unsent: Bool { google.unsent }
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
    func keepRefusal(_ id: String, for steps: [String]) { google.keepRefusal(id, for: steps) }
    func waits(_ eventID: String) -> Bool { google.waits(eventID) }
    var queueProblem: String? { google.queueProblem }
    func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope> { google.held(occurrence, to: fields) }
    func syncNow(force: Bool) { google.syncNow(force: force); local?.syncNow(force: force) }
    func setForeground(_ foreground: Bool) { google.setForeground(foreground); local?.setForeground(foreground) }
}
