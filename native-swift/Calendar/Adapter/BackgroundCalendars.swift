import Foundation

/// The other accounts of this Mac, always read off the main thread: macOS takes tens of milliseconds to answer, and the window
/// waited for it. Meanwhile there is what the last reading left, also from the last launch, said to be under way (`refreshing`).
/// What was never read is `CalendarFailure.loading`: never an empty calendar nor a permission that is missing. When macOS does not
/// answer in `patience` nothing is under way any more: there is what was known, also nothing, and `outdated` says so. Google's goes on.
final class BackgroundCalendars: CalendarBackend, CalendarSourceIdentifying {
    /// One reading: the calendars, and the events of `ids` between `start` and `end`.
    struct Reading: Codable, Equatable {
        struct Entry: Codable, Equatable { var option: CalendarOption, account: String? }
        var calendars: [Entry], ids: [String] = [], start = Date.distantPast, end = Date.distantPast, events: [CalendarEvent] = []
    }
    var onChange: () -> Void = {}
    static let name = "mac-calendars.json", old = "macOS no contesta: se ve lo último que se leyó"
    private let make: () -> any CalendarBackend, permitted: () -> Bool, file: URL?, patience: TimeInterval
    private let queue = DispatchQueue(label: "deep-work.mac-calendars", qos: .userInitiated)
    /// Made and asked only on `queue`.
    private var backend: (any CalendarBackend)?
    // From here on, main thread only.
    private var known: Reading?, wanted: Reading
    /// The calendars asked for since the launch: a copy never keeps one he no longer shows.
    private var asked: Set<String> = []
    /// The reading under way, and the one macOS has left without an answer.
    private var turn = 0, silent = false
    /// Some of what was last asked for is not in the copy, and macOS does not answer.
    private(set) var lacking = false
    /// `current`: nothing has changed since `known` was read. `told`: somebody was told to wait and has to hear that it is over.
    private var current = false, reading = false, told = false
    /// `quiet`: the reading under way is only to make sure, and nobody is told. `due`: one more of those, after it.
    private var quiet = false, due = false
    /// An empty list came where there were calendars: asked again after a moment (`held`) before it is believed.
    private var doubted = false, held = false
    private var zone: NSObjectProtocol?

    init(file: URL? = nil, clock: () -> Date = Date.init, patience: TimeInterval = 15, permitted: @escaping () -> Bool = { true }, _ make: @escaping () -> any CalendarBackend) {
        self.file = file; self.make = make; self.patience = patience; self.permitted = permitted
        known = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Reading.self, from: $0) }
        // Wide, as Google's: going from day to day asks nothing.
        let day = Calendar.current.startOfDay(for: clock())
        wanted = Reading(calendars: [], ids: known?.ids ?? [], start: day.addingTimeInterval(-35 * 86400), end: day.addingTimeInterval(120 * 86400))
        // An all-day event is kept as the midnights of the zone it was read in.
        zone = NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in self?.changed() }
    }
    deinit { if let zone { NotificationCenter.default.removeObserver(zone) } }

    /// Without its permission or its account there is no copy either.
    static func clear(_ directory: URL?) { if let directory { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) } }

    var refreshing: Bool { let waiting = !silent && (reading && !quiet || !current); if waiting { told = true }; return waiting }
    var outdated: String? { silent && known != nil ? Self.old : nil }
    var unlisted: Bool { silent && known == nil }
    /// macOS says when something changes, but not always: coming back to the app, waking up and «Reintentar» make sure.
    func syncNow(force: Bool) { reread() }
    func setForeground(_ foreground: Bool) { if foreground { reread() } }
    private func reread() { if reading || held { due = true } else { current = false; refresh(quietly: true) } }
    func calendars() throws -> [CalendarOption] {
        refresh()
        guard let known else { if silent { return [] }; told = true; throw CalendarFailure.loading }
        return known.calendars.map(\.option)
    }
    func sourceIdentifier(calendarID: String) -> String? { known?.calendars.first { $0.option.id == calendarID }?.account }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        asked.formUnion(calendarIDs)
        if !Set(calendarIDs).isSubset(of: wanted.ids) || start < wanted.start || end > wanted.end {
            wanted.ids = Set(wanted.ids).union(calendarIDs).sorted(); wanted.start = min(start, wanted.start); wanted.end = max(end, wanted.end)
            current = false
        }
        refresh()
        lacking = known.map { !Set(calendarIDs).isSubset(of: $0.ids) || start < $0.start || end > $0.end } ?? true
        if lacking, !silent { told = true; throw CalendarFailure.loading }
        return (known?.events ?? []).filter { event in
            guard calendarIDs.contains(event.calendarID), let from = CalendarDates.parse(event.start), let to = CalendarDates.parse(event.end) else { return false }
            return from < end && (to > start || from == to && from >= start)
        }
    }

    private func refresh(quietly: Bool = false) {
        guard !current, !reading, !held else { return }
        reading = true; quiet = quietly
        // Whatever changes from here on is for the next reading.
        current = true
        let wanted = wanted
        turn += 1; let turn = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self, reading, self.turn == turn else { return }
            silent = true; told = false; onChange()
        }
        queue.async { [self] in
            let result = Result { try ask(wanted) }
            DispatchQueue.main.async { self.finish(result) }
        }
    }
    private func ask(_ wanted: Reading) throws -> Reading {
        guard permitted() else { throw CalendarFailure.permission }
        let backend = backend ?? make()
        if self.backend == nil {
            self.backend = backend
            backend.onChange = { [weak self] in DispatchQueue.main.async { self?.changed() } }
        }
        var value = wanted; let accounts = backend as? CalendarSourceIdentifying
        value.calendars = try backend.calendars().map { Reading.Entry(option: $0, account: accounts?.sourceIdentifier(calendarID: $0.id)) }
        value.events = wanted.ids.isEmpty ? [] : try backend.read(start: wanted.start, end: wanted.end, calendarIDs: wanted.ids)
        return value
    }
    private func changed() { current = false; refresh() }
    private func finish(_ result: Result<Reading, Error>) {
        reading = false
        var news = silent
        silent = false
        if case .success(let value) = result, value.calendars.isEmpty, known?.calendars.isEmpty == false, !doubted {
            doubted = true; held = true; current = false
            DispatchQueue.main.asyncAfter(deadline: .now() + patience / 5) { [weak self] in self?.held = false; self?.refresh() }
            if news { onChange() }
            return
        }
        doubted = false
        switch result {
        case .success(var value):
            value.ids = value.ids.filter(asked.contains); value.events = value.events.filter { asked.contains($0.calendarID) }
            if value != known { news = true; known = value; save(value) }
        case .failure(CalendarFailure.permission):
            known = Reading(calendars: []); news = true
            if let file { queue.async { try? FileManager.default.removeItem(at: file) } }
        // As one that does not answer: what was known stays, said to be old.
        case .failure: silent = true; news = true
        }
        wanted.ids = asked.sorted()
        // Something changed meanwhile: who waits goes on waiting, for the reading that has it.
        refresh()
        if due, !reading { due = false; current = false; refresh(quietly: true) }
        if news || told && (!reading || quiet) { told = told && reading && !quiet; onChange() }
    }
    private func save(_ value: Reading) {
        guard let file else { return }
        queue.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            let manager = FileManager.default, folder = file.deletingLastPathComponent()
            try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
            // As Google's: created 0600 under another name and then renamed, so it is never readable by others nor half written.
            let temporary = folder.appendingPathComponent("." + file.lastPathComponent + ".tmp")
            guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
            if rename(temporary.path, file.path) != 0 { try? manager.removeItem(at: temporary) }
        }
    }

    // Read only: Google is the one that writes.
    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent { throw CalendarFailure.unavailable("Ese calendario es de solo lectura en Deep Work.") }
    func delete(_ value: CalendarEvent) throws { throw CalendarFailure.unavailable("Ese calendario es de solo lectura en Deep Work.") }
}
