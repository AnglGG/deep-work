import Foundation

/// Google Calendar through its API. Reads come from a per-calendar window kept fresh by polling
/// (`updatedMin`); writes are conditional on the event etag, so a change made elsewhere is never overwritten.
final class GoogleCalendarBackend: CalendarBackend {
    static let base = "https://www.googleapis.com/calendar/v3"
    struct Window { var range: CalendarRange, events: [CalendarEvent], checked: Date }
    let session: GoogleSession, clock: () -> Date, makeID: () -> String
    var onChange: () -> Void = {}
    var calendarList: [(option: CalendarOption, role: String)]? { didSet { persist() } }
    var windows: [String: Window] = [:] { didSet { if !touchingChecks { persist() } } }
    /// A poll that found nothing new only moves `checked`: not worth re-encoding the whole copy on disk every 15 s.
    /// A restored window is read again in full at launch, and an older `checked` only makes the next poll look further back.
    private var touchingChecks = false
    var timer: Timer?
    var polling = false
    /// Versions of the events held in `windows`; both change together on the main thread, so a
    /// write's If-Match is always the version of the content the write boundary revalidated.
    var etags: [String: String] = [:] { didSet { persist() } }
    /// Client ids of inserts whose outcome is unknown, reused by the next attempt (no duplicates).
    var pendingInserts: [String: String] = [:]
    /// Each calendar's default popup reminder (minutes), for events that use the defaults.
    var defaultReminders: [String: Int] { get { seriesLock.withLock { reminderDefaults } } set { seriesLock.withLock { reminderDefaults = newValue } } }
    /// Series id → its rule lines, read once from the series' first event (instances do not carry them).
    /// Polling reads them off the main thread, hence the lock.
    var seriesRules: [String: [String]] { get { seriesLock.withLock { rulesBySeries } } set { seriesLock.withLock { rulesBySeries = newValue } } }
    private var reminderDefaults: [String: Int] = [:], rulesBySeries: [String: [String]] = [:]
    private let seriesLock = NSLock()
    /// Per event with background writes on their way (main thread): the etag the next PATCH sends, the last event
    /// Google confirmed (nil: gone from Google), the fields on screen and how many writes are left.
    struct PendingWrite { var chainTag: String?; var settled: CalendarEvent?; var settledTag: String?; var shown: CalendarEvent; var count = 0 }
    var pendingWrites: [String: PendingWrite] = [:]

    init(session: GoogleSession, clock: @escaping () -> Date = Date.init, makeID: @escaping () -> String = GoogleCalendarBackend.newID) {
        self.session = session; self.clock = clock; self.makeID = makeID
    }
    deinit { timer?.invalidate() }

    /// The last list and windows on disk (production): shown at once on launch, then revalidated in the background.
    private(set) var cache: GoogleCalendarCache?
    /// Restored from disk and not read from Google yet: the first read of each revalidates it.
    private var revalidating: Set<String> = [], listStale = false
    /// When Google's calendar list was last read (nil: never in this run).
    private var listCheckedAt: Date?
    /// Paints `cache`'s snapshot of this account (if any) and keeps it current from now on.
    func restore(from cache: GoogleCalendarCache) {
        if let snapshot = cache.load(account: session.account) {
            calendarList = snapshot.calendars?.map { (option: $0.option, role: $0.role) }
            windows = snapshot.windows.mapValues { Window(range: CalendarRange(start: $0.start, end: $0.end), events: $0.events, checked: $0.checked) }
            etags = snapshot.etags; defaultReminders = snapshot.reminders
            revalidating = Set(windows.keys); loadedOnce = revalidating; listStale = calendarList != nil
        }
        self.cache = cache
    }
    func persist() {
        cache?.save { [weak self] in
            guard let self else { return nil }
            return GoogleCalendarCache.Snapshot(account: session.account,
                calendars: calendarList?.map { .init(option: $0.option, role: $0.role) },
                windows: windows.mapValues { .init(start: $0.range.start, end: $0.range.end, events: $0.events, checked: $0.checked) },
                etags: etags, reminders: defaultReminders)
        }
    }
    /// A launch read is on its way: the list or a calendar's window, first read or revalidation of the saved copy.
    var refreshing: Bool { listLoading || !windowsLoading.isEmpty }
    /// Google event ids: base32hex (a–v, 0–9), 5–1024 characters.
    static func newID() -> String {
        let alphabet = Array("0123456789abcdefghijklmnopqrstuv")
        return "de" + String((0..<24).map { _ in alphabet[Int.random(in: 0..<32)] })
    }
    func startPolling(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, !self.polling else { return }
            // A window whose launch read is on its way is not checked twice.
            self.polling = true; let current = self.windows.filter { !self.windowsLoading.contains($0.key) }
            DispatchQueue.global(qos: .utility).async { self.poll(current) }
        }
    }

    /// Production: the first read after launch (no calendar list, no window yet) happens off the main thread and
    /// arrives with `onChange`, so the window paints before Google answers. Until then reads throw `.loading`.
    var loadsInBackground = false
    private var listLoading = false, windowsLoading: Set<String> = []
    /// Calendars read at least once: after a write empties a window it is read again at once, as before.
    private var loadedOnce: Set<String> = []
    /// A background load that failed: thrown by the next reads for a few seconds instead of asking again at once.
    /// Kept per load (the list, each calendar), so one that succeeds does not forget another's failure.
    private var loadFailures: [String: (error: Error, at: Date)] = [:]
    private static let listLoad = "\u{0}list"
    private func pendingFailure(_ loads: [String]) throws {
        for load in loads {
            guard let failure = loadFailures[load] else { continue }
            if clock().timeIntervalSince(failure.at) < 10 { throw failure.error }
            loadFailures[load] = nil
        }
    }
    private func background(_ load: String, _ work: @escaping () throws -> () -> Void, finally done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                done()
                switch result {
                case .success(let apply): apply(); self.loadFailures[load] = nil
                case .failure(let error): self.loadFailures[load] = (error, self.clock())
                }
                self.onChange()
            }
        }
    }

    func calendars() throws -> [CalendarOption] {
        if let calendarList {
            // The saved list is shown while Google is asked again (after a failure, not before 10 s).
            let retry = loadFailures[Self.listLoad].map { clock().timeIntervalSince($0.at) >= 10 } ?? true
            // A calendar added in Google while the app runs appears on a later read (the list is asked again after 5 min).
            let old = listCheckedAt.map { clock().timeIntervalSince($0) >= 300 } ?? true
            if listStale || old, loadsInBackground, !listLoading, retry {
                listLoading = true
                background(Self.listLoad, { let list = try self.loadList()
                    return { self.calendarList = list; self.listStale = false; self.listCheckedAt = self.clock() } },
                           finally: { self.listLoading = false })
            }
            return calendarList.map(\.option)
        }
        guard loadsInBackground else { let list = try loadList(); calendarList = list; listCheckedAt = clock(); return list.map(\.option) }
        try pendingFailure([Self.listLoad])
        if !listLoading {
            listLoading = true
            background(Self.listLoad, { let list = try self.loadList(); return { self.calendarList = list; self.listCheckedAt = self.clock() } },
                       finally: { self.listLoading = false })
        }
        throw CalendarFailure.loading
    }
    func loadList() throws -> [(option: CalendarOption, role: String)] {
        var items: [[String: Any]] = [], page: String?
        repeat {
            let json = try get("/users/me/calendarList", ["maxResults": "250", "pageToken": page])
            items += json["items"] as? [[String: Any]] ?? []; page = json["nextPageToken"] as? String
        } while page != nil
        let list = items.compactMap { item -> (CalendarOption, String)? in
            guard let id = item["id"] as? String else { return nil }
            if let minutes = (item["defaultReminders"] as? [[String: Any]])?.first(where: { $0["method"] as? String == "popup" })?["minutes"] as? Int {
                defaultReminders[id] = minutes
            }
            let role = item["accessRole"] as? String ?? "reader"
            return (CalendarOption(id: id, title: item["summaryOverride"] as? String ?? item["summary"] as? String ?? id,
                source: "Google · " + session.account, writable: role == "owner" || role == "writer",
                isDefault: item["primary"] as? Bool == true), role)
        }
        return list.map { (option: $0.0, role: $0.1) }
    }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        let wanted = { (clock: () -> Date) -> CalendarRange in
            let day = Calendar.current.startOfDay(for: clock())
            return CalendarRange(start: min(start, day.addingTimeInterval(-35 * 86400)), end: max(end, day.addingTimeInterval(120 * 86400)))
        }
        // Calendars never read yet load off the main thread; a wider range of a known calendar is read here as before.
        // A saved window that does not cover the range (an old copy) loads the same way instead of on the main thread.
        let covers = { (id: String) in self.windows[id].map { $0.range.start <= start && $0.range.end >= end } ?? false }
        let cold = loadsInBackground ? calendarIDs.filter {
            (windows[$0] == nil && !loadedOnce.contains($0)) || (revalidating.contains($0) && !covers($0))
        } : []
        if !cold.isEmpty {
            try pendingFailure(cold)
            let wide = wanted(clock)
            for id in cold where windowsLoading.insert(id).inserted {
                background(id, {
                    let fetched = try self.fetch(calendarID: id, range: wide), now = self.clock()
                    return { self.publish(id, Window(range: wide, events: fetched.events, checked: now), fetched.etags) }
                }, finally: { self.windowsLoading.remove(id); self.revalidating.remove(id) })
            }
            throw CalendarFailure.loading
        }
        // Saved windows are shown as they are and read again once in the background; the poll heals a failed read.
        for id in calendarIDs where loadsInBackground && revalidating.contains(id) && !windowsLoading.contains(id) {
            windowsLoading.insert(id)
            let wide = wanted(clock)
            background(id, {
                let fetched = try self.fetch(calendarID: id, range: wide), now = self.clock()
                return { self.publish(id, Window(range: wide, events: fetched.events, checked: now), fetched.etags) }
            }, finally: { self.windowsLoading.remove(id); self.revalidating.remove(id) })
        }
        return try calendarIDs.flatMap { id -> [CalendarEvent] in
            if let window = windows[id], window.range.start <= start, window.range.end >= end {
                return window.events.filter { overlaps($0, start, end) }
            }
            let wide = wanted(clock)
            let fetched = try fetch(calendarID: id, range: wide)
            publish(id, Window(range: wide, events: fetched.events, checked: clock()), fetched.etags)
            return fetched.events.filter { overlaps($0, start, end) }
        }
    }
    func overlaps(_ event: CalendarEvent, _ start: Date, _ end: Date) -> Bool {
        guard let s = CalendarDates.parse(event.start), let e = CalendarDates.parse(event.end) else { return false }
        return s < end && e > start || s == e && s >= start && s < end
    }
    func publish(_ id: String, _ window: Window, _ versions: [String: String]) {
        windows[id]?.events.forEach { etags[$0.eventID] = nil }
        var window = window; window.events.removeAll { deleting[$0.eventID] != nil }
        windows[id] = window; etags.merge(versions) { $1 }; loadedOnce.insert(id)
        // A block on its way to Google keeps its new fields; what Google sent is what a refusal goes back to.
        for (eventID, var pending) in pendingWrites where pending.shown.calendarID == id {
            pending.settled = window.events.first { $0.eventID == eventID }; pending.settledTag = versions[eventID]
            pendingWrites[eventID] = pending; store(pending.shown, etag: etags[eventID])
        }
    }
    func fetch(calendarID: String, range: CalendarRange) throws -> (events: [CalendarEvent], etags: [String: String]) {
        var events: [CalendarEvent] = [], versions: [String: String] = [:], page: String?
        repeat {
            let json = try get("/calendars/\(escape(calendarID))/events", ["singleEvents": "true", "maxResults": "2500",
                "timeMin": CalendarDates.text(range.start), "timeMax": CalendarDates.text(range.end), "pageToken": page])
            for item in json["items"] as? [[String: Any]] ?? [] {
                guard let event = snapshot(item, calendarID: calendarID), !event.cancelled else { continue }
                events.append(event); versions[event.eventID] = item["etag"] as? String
            }
            page = json["nextPageToken"] as? String
        } while page != nil
        return (rules(events), versions)
    }
    /// Cheap change check per cached calendar; a hit reloads that window and notifies once.
    func poll(_ current: [String: Window]) {
        var changed = false
        defer { DispatchQueue.main.async { self.polling = false; if changed { self.onChange() } } }
        for (id, window) in current {
            guard let json = try? get("/calendars/\(escape(id))/events", ["updatedMin": CalendarDates.text(window.checked.addingTimeInterval(-5)),
                "showDeleted": "true", "maxResults": "1", "fields": "items(id)"]) else { continue }
            let now = clock()
            if (json["items"] as? [Any])?.isEmpty == false {
                guard let fetched = try? fetch(calendarID: id, range: window.range) else { continue }
                DispatchQueue.main.sync { publish(id, Window(range: window.range, events: fetched.events, checked: now), fetched.etags) }; changed = true
            } else { DispatchQueue.main.sync { touchingChecks = true; windows[id]?.checked = now; touchingChecks = false } }
        }
    }

    /// The fields Deep Work writes: title, description, times (a date when all day), colour, guests, Meet and, for a
    /// new series, its rule. A recurring write names the time zone the rule expands in.
    func body(_ value: CalendarEvent, replacing expected: CalendarEvent?, rule: [String]? = nil) -> [String: Any] {
        let recurring = rule != nil || expected?.recurrent == true
        func time(_ text: String) -> [String: Any] {
            let date = CalendarDates.parse(text)!
            if value.allDay {
                let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
                formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = .current; formatter.dateFormat = "yyyy-MM-dd"
                return ["date": formatter.string(from: date), "dateTime": NSNull()]
            }
            var time: [String: Any] = ["dateTime": CalendarDates.text(date)]
            if recurring { time["timeZone"] = TimeZone.current.identifier }
            if expected?.allDay == true { time["date"] = NSNull() }
            return time
        }
        var body: [String: Any] = ["summary": value.title, "description": value.notes,
            "start": time(value.start), "end": time(value.end)]
        if !value.url.isEmpty { body["extendedProperties"] = ["private": ["deepworkURL": value.url]] }
        else if expected?.url.isEmpty == false { body["extendedProperties"] = ["private": ["deepworkURL": NSNull()]] }
        if !value.colorID.isEmpty { body["colorId"] = value.colorID } else if expected?.colorID.isEmpty == false { body["colorId"] = NSNull() }
        if !value.attendees.isEmpty || expected?.attendees.isEmpty == false {
            body["attendees"] = value.attendees.map { guest -> [String: Any] in
                var entry: [String: Any] = ["email": guest.email]
                if !guest.name.isEmpty { entry["displayName"] = guest.name }
                if guest.status != "needsAction" { entry["responseStatus"] = guest.status }
                if guest.organizer { entry["organizer"] = true }
                return entry
            }
        }
        if value.addMeet && value.meetURL.isEmpty {
            body["conferenceData"] = ["createRequest": ["requestId": makeID(), "conferenceSolutionKey": ["type": "hangoutsMeet"]]]
        } else if value.meetURL.isEmpty, expected?.meetURL.isEmpty == false { body["conferenceData"] = NSNull() }
        if let rule { body["recurrence"] = rule }
        if let expected, expected.reminderMinutes != value.reminderMinutes { body["reminders"] = Self.reminders(value.reminderMinutes) }
        return body
    }
    /// Meet needs `conferenceDataVersion=1`; guests hear about the change from Google.
    func query(_ value: CalendarEvent, replacing expected: CalendarEvent?) -> [String: String?] {
        var query: [String: String?] = ["conferenceDataVersion": "1"]
        if !value.attendees.isEmpty || expected?.attendees.isEmpty == false { query["sendUpdates"] = "all" }
        return query
    }
    static func reminders(_ minutes: Int?) -> [String: Any] {
        ["useDefault": false, "overrides": minutes.map { [["method": "popup", "minutes": $0]] } ?? [] as [Any]]
    }

    /// A single event given a rule becomes a series; one occurrence keeps its series' rule. Another calendar
    /// moves the event there (Google `move`) after the conditional patch; a lone occurrence cannot move.
    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        let plan = try planSave(value, replacing: expected)
        return try finishSave(plan, send(plan))
    }
    /// A save in three steps: planned and finished on the main thread (they read and change the cached windows, versions and
    /// pending ids), sent anywhere. `save` runs the three in a row; `saveInBackground` sends on `writes`, one request at a time.
    struct SavePlan {
        let value: CalendarEvent, expected: CalendarEvent?, startsSeries: Bool, moves: Bool
        let body: [String: Any], query: [String: String?], etag: String?, insertKey: String?
    }
    struct SaveAnswer { var patched: [String: Any]?, json: [String: Any]?, failure: Error? }
    let writes = DispatchQueue(label: "deepwork.google.writes", qos: .userInitiated)
    var savesInBackground: Bool { loadsInBackground }
    func saveInBackground(_ value: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        let plan: SavePlan
        do { plan = try planSave(value, replacing: expected) } catch {
            DispatchQueue.main.async { completion(.failure(error)) }; return
        }
        if let expected, !plan.moves, !plan.startsSeries { saveShown(plan, expected, completion); return }
        writes.async {
            let answer = self.send(plan)
            DispatchQueue.main.async { completion(Result { try self.finishSave(plan, answer) }) }
        }
    }
    /// A change to one event (a dragged or resized block) shows in the saved window at once. Its PATCH sends the etag
    /// the write boundary revalidated, and each next one for the same event the etag the one before got back (never one
    /// a poll brought, which would overwrite a change made elsewhere). While any is on its way the window keeps the
    /// newest fields, polls included; when the last answers, a success shows Google's event and a refusal the last one
    /// Google confirmed.
    func saveShown(_ plan: SavePlan, _ expected: CalendarEvent, _ completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        let id = expected.eventID, path = "/calendars/\(escape(expected.calendarID))/events/\(escape(id))"
        var shown = plan.value; shown.eventID = id; shown.seriesID = expected.seriesID; shown.originalStart = expected.originalStart
        var pending = pendingWrites[id] ?? PendingWrite(chainTag: plan.etag, settled: expected, settledTag: plan.etag, shown: shown)
        pending.count += 1; pending.shown = shown; pendingWrites[id] = pending
        store(shown, etag: etags[id])
        writes.async { [self] in
            let etag = DispatchQueue.main.sync { self.pendingWrites[id]?.chainTag }
            let result = Result { try self.write("PATCH", path, plan.body, etag: etag, query: plan.query) }.flatMap { json in
                snapshot(json, calendarID: expected.calendarID).map { Result<(CalendarEvent, String?), Error>.success(($0, json["etag"] as? String)) }
                    ?? .failure(CalendarFailure.unavailable("Google devolvió un evento no válido."))
            }
            DispatchQueue.main.async { [self] in
                guard var pending = pendingWrites[id] else { return }
                pending.count -= 1
                if case .success(var (event, tag)) = result {
                    if event.recurrence.isEmpty, let rules = seriesRules[event.seriesID] { event.recurrence = rules }
                    pending.chainTag = tag; pending.settled = event; pending.settledTag = tag
                }
                settle(id, pending, calendarID: expected.calendarID)
                completion(result.map { $0.0 })
            }
        }
    }
    /// One write of `id` answered: while others are on their way the window keeps the newest fields; after the last,
    /// Google's answer, or after a refusal the last event Google confirmed (none: the block goes). `store` keeps a block being deleted out.
    func settle(_ id: String, _ pending: PendingWrite, calendarID: String) {
        if pending.count > 0 {
            pendingWrites[id] = pending
            store(pending.shown, etag: etags[id])
            return
        }
        pendingWrites[id] = nil
        if let settled = pending.settled { store(settled, etag: pending.settledTag) }
        else { windows[calendarID]?.events.removeAll { $0.eventID == id } }
    }
    /// A new block (BloqueGestos 3) shows in its window at once, with the id its insert sends, so it can be moved, edited,
    /// deleted or undone before Google answers: those writes queue on `writes` behind the insert. A refusal takes it away.
    func createShown(_ value: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent {
        let plan = try planSave(value, replacing: nil)
        guard let id = plan.body["id"] as? String else { throw CalendarFailure.invalid("Bloque no válido.") }
        var shown = value
        shown.eventID = id; shown.seriesID = id; shown.isOwn = true; shown.editable = true; shown.recurrent = !value.recurrence.isEmpty
        shown.calendarTitle = calendarList?.first { $0.option.id == value.calendarID }?.option.title ?? ""
        var pending = pendingWrites[id] ?? PendingWrite(chainTag: nil, settled: nil, settledTag: nil, shown: shown)
        pending.count += 1; pending.shown = shown; pendingWrites[id] = pending
        store(shown, etag: nil)
        writes.async { [self] in
            let answer = send(plan)
            DispatchQueue.main.async { [self] in
                let result = Result { try finishSave(plan, answer) }
                guard var pending = pendingWrites[id] else { completion(result); return }
                pending.count -= 1
                if case .success(let event) = result { pending.chainTag = etags[id]; pending.settled = event; pending.settledTag = etags[id] }
                settle(id, pending, calendarID: value.calendarID)
                completion(result)
            }
        }
        return shown
    }
    /// Events whose DELETE is on its way, out of their window (polls included) until Google answers; a refusal puts them back.
    var deleting: [String: CalendarEvent] = [:]
    /// ⌫ without waiting (BloqueGestos): the block leaves its window at once; the DELETE queues on `writes` behind any write
    /// of the same event and sends the version the last one got back.
    func deleteShown(_ value: CalendarEvent, completion: @escaping (Error?) -> Void) {
        let id = value.eventID, path = "/calendars/\(escape(value.calendarID))/events/\(escape(id))"
        deleting[id] = windows[value.calendarID]?.events.first { $0.eventID == id } ?? value
        windows[value.calendarID]?.events.removeAll { $0.eventID == id }
        writes.async { [self] in
            let etag = DispatchQueue.main.sync { self.pendingWrites[id]?.chainTag ?? self.etags[id] }
            let result = Result { _ = try self.write("DELETE", path, nil, etag: etag) }
            DispatchQueue.main.async { [self] in
                let removed = deleting.removeValue(forKey: id)
                switch result {
                case .success: if pendingWrites[id] == nil { etags[id] = nil }; completion(nil)
                case .failure(let error):
                    // Back on screen only if Google has it (an insert it refused has nothing to come back to).
                    if let back = pendingWrites[id]?.shown ?? removed, pendingWrites[id] != nil || etags[id] != nil { store(back, etag: etags[id]) }
                    completion(error)
                }
            }
        }
    }
    func planSave(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> SavePlan {
        let startsSeries = expected?.recurrent != true && !value.recurrence.isEmpty
        let moves = expected.map { $0.calendarID != value.calendarID } ?? false
        if moves, expected?.recurrent == true {
            throw CalendarFailure.invalid("Una sola repetición no cambia de calendario: elige «Todos» o «Este y los siguientes».")
        }
        var body = self.body(value, replacing: expected, rule: startsSeries ? value.recurrence : nil)
        let query = self.query(value, replacing: expected)
        guard let expected else {
            let key = [value.calendarID, value.url.isEmpty ? value.title + "|" + value.start + "|" + value.end : value.url].joined(separator: "|")
            // The id of an insert whose answer was lost is sent again (no duplicates); one still on its way, or already
            // deleted, belongs to another block (a «Deshacer» of the same title and hours), which gets its own.
            let retry = pendingInserts[key].flatMap { pendingWrites[$0] == nil && deleting[$0] == nil ? $0 : nil }
            let id = retry ?? makeID(); pendingInserts[key] = id
            body["id"] = id
            body["reminders"] = Self.reminders(value.reminderMinutes)
            return SavePlan(value: value, expected: nil, startsSeries: startsSeries, moves: moves, body: body, query: query, etag: nil, insertKey: key)
        }
        return SavePlan(value: value, expected: expected, startsSeries: startsSeries, moves: moves, body: body, query: query, etag: etags[expected.eventID], insertKey: nil)
    }
    /// Requests only: touches no cached state, so it may run off the main thread.
    func send(_ plan: SavePlan) -> SaveAnswer {
        var answer = SaveAnswer()
        if let expected = plan.expected {
            do {
                let json = try write("PATCH", "/calendars/\(escape(expected.calendarID))/events/\(escape(expected.eventID))", plan.body, etag: plan.etag, query: plan.query)
                answer.patched = json; answer.json = json
                if plan.moves { answer.json = try move(expected.eventID, from: expected.calendarID, to: plan.value.calendarID) }
            } catch { answer.json = nil; answer.failure = error }
        } else {
            do { answer.json = try create(calendarID: plan.value.calendarID, body: plan.body, query: plan.query) } catch { answer.failure = error }
        }
        return answer
    }
    func finishSave(_ plan: SavePlan, _ answer: SaveAnswer) throws -> CalendarEvent {
        let value = plan.value
        if let expected = plan.expected {
            if answer.patched != nil, plan.startsSeries { windows[expected.calendarID] = nil }
            if let failure = answer.failure {
                if let patched = answer.patched, let event = snapshot(patched, calendarID: expected.calendarID) { store(event, etag: patched["etag"] as? String) }
                throw failure
            }
            if plan.moves {
                windows[expected.calendarID]?.events.removeAll { $0.eventID == expected.eventID }
                if plan.startsSeries { windows[value.calendarID] = nil }
            }
        } else if let key = plan.insertKey {
            if let failure = answer.failure {
                if case CalendarFailure.unavailable = failure {} else { pendingInserts[key] = nil }
                throw failure
            }
            pendingInserts[key] = nil
        }
        guard let json = answer.json, var event = snapshot(json, calendarID: value.calendarID) else {
            throw CalendarFailure.unavailable("Google devolvió un evento no válido.")
        }
        if event.recurrence.isEmpty, let rules = seriesRules[event.seriesID] { event.recurrence = rules }
        store(event, etag: json["etag"] as? String)
        return event
    }
    func move(_ eventID: String, from calendarID: String, to destination: String) throws -> [String: Any] {
        try write("POST", "/calendars/\(escape(calendarID))/events/\(escape(eventID))/move", nil, etag: nil, query: ["destination": destination])
    }
    /// A retry after a lost response sends the same client id; 409 means it already exists,
    /// unless it was deleted meanwhile (Google keeps deleted ids), which is a conflict.
    func create(calendarID: String, body: [String: Any], query: [String: String?] = [:]) throws -> [String: Any] {
        let path = "/calendars/\(escape(calendarID))/events", id = body["id"] as! String
        do { return try write("POST", path, body, etag: nil, query: query) } catch CalendarFailure.unavailable {
            do { return try write("POST", path, body, etag: nil, query: query) } catch CalendarFailure.conflict { return try existing(path + "/" + id) }
        } catch CalendarFailure.conflict { return try existing(path + "/" + id) }
    }

    // MARK: Series (BloqueGestos 6)

    var editsOccurrences: Bool { true }
    /// Instances carry no rule: each series' first event is read once and its rule copied to them.
    func rules(_ events: [CalendarEvent]) -> [CalendarEvent] {
        events.map { event in
            guard event.recurrent, !event.seriesID.isEmpty else { return event }
            var value = event
            if seriesRules[event.seriesID] == nil, let master = try? get("/calendars/\(escape(event.calendarID))/events/\(escape(event.seriesID))", ["fields": "recurrence"]) {
                seriesRules[event.seriesID] = master["recurrence"] as? [String] ?? []
            }
            value.recurrence = seriesRules[event.seriesID] ?? []
            return value
        }
    }
    func master(_ occurrence: CalendarEvent) throws -> (json: [String: Any], path: String) {
        let path = "/calendars/\(escape(occurrence.calendarID))/events/\(escape(occurrence.seriesID))"
        return (try get(path, [:]), path)
    }
    /// The series' rule ending just before `occurrence` (UNTIL in UTC; COUNT dropped, UNTIL bounds it).
    static func cut(_ rules: [String], before start: Date) -> [String] {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC"); formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let until = formatter.string(from: start.addingTimeInterval(-1))
        return rules.map { line in
            guard line.hasPrefix("RRULE:") else { return line }
            let parts = line.dropFirst(6).split(separator: ";").filter { !$0.hasPrefix("UNTIL=") && !$0.hasPrefix("COUNT=") }
            return "RRULE:" + (parts + ["UNTIL=" + until]).joined(separator: ";")
        }
    }
    /// A rule from this occurrence on: COUNT becomes what is left after `before` occurrences (UNTIL stays).
    static func following(_ rules: [String], before: Int) -> [String] {
        rules.map { line in
            guard line.hasPrefix("RRULE:") else { return line }
            return "RRULE:" + line.dropFirst(6).split(separator: ";").map { part in
                guard part.hasPrefix("COUNT="), let count = Int(part.dropFirst(6)) else { return String(part) }
                return "COUNT=\(max(1, count - before))"
            }.joined(separator: ";")
        }
    }
    /// Occurrences of the series that started before `start` (cancelled ones count: COUNT includes them).
    func occurrences(of occurrence: CalendarEvent, before start: Date) throws -> Int {
        var count = 0, page: String?
        repeat {
            let json = try get("/calendars/\(escape(occurrence.calendarID))/events/\(escape(occurrence.seriesID))/instances",
                ["showDeleted": "true", "maxResults": "2500", "fields": "items(originalStartTime,start),nextPageToken", "pageToken": page])
            count += (json["items"] as? [[String: Any]] ?? []).filter { item in
                (date(item["originalStartTime"] as? [String: Any] ?? item["start"] as? [String: Any] ?? [:])).map { $0 < start } ?? false
            }.count
            page = json["nextPageToken"] as? String
        } while page != nil
        return count
    }
    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        guard scope != .this else { return try save(fields, replacing: occurrence) }
        let (json, path) = try master(occurrence)
        let rules = json["recurrence"] as? [String] ?? occurrence.recurrence
        let calendarID = occurrence.calendarID
        defer { windows[calendarID] = nil; seriesRules[occurrence.seriesID] = nil }
        guard let oldStart = CalendarDates.parse(occurrence.originalStart.isEmpty ? occurrence.start : occurrence.originalStart),
              let newStart = CalendarDates.parse(fields.start), let newEnd = CalendarDates.parse(fields.end) else {
            throw CalendarFailure.invalid("Intervalo no válido.")
        }
        // «No se repite» on a series removes its rule; the same rule (or none read) keeps it.
        let removed = fields.recurrence.isEmpty && !occurrence.recurrence.isEmpty
        let unchanged = fields.recurrence == occurrence.recurrence
        switch scope {
        case .all:
            guard let masterStart = date(json["start"] as? [String: Any] ?? [:]) else { throw CalendarFailure.unavailable("Google devolvió una serie no válida.") }
            var whole = fields
            // Without a rule the series becomes the one event being edited, at its times.
            if !removed {
                let shifted = masterStart.addingTimeInterval(newStart.timeIntervalSince(CalendarDates.parse(occurrence.start) ?? oldStart))
                whole.start = CalendarDates.text(shifted); whole.end = CalendarDates.text(shifted.addingTimeInterval(newEnd.timeIntervalSince(newStart)))
            }
            var sent = try write("PATCH", path, body(whole, replacing: occurrence, rule: removed ? [] : unchanged || fields.recurrence.isEmpty ? rules : fields.recurrence),
                                 etag: json["etag"] as? String, query: query(whole, replacing: occurrence))
            if fields.calendarID != calendarID {
                sent = try move(occurrence.seriesID, from: calendarID, to: fields.calendarID); windows[fields.calendarID] = nil
            }
            guard let event = snapshot(sent, calendarID: fields.calendarID) else { throw CalendarFailure.unavailable("Google devolvió un evento no válido.") }
            return event
        default:
            // The continuation is inserted first and the original cut after, so a failure never loses occurrences:
            // a failed insert changes nothing, a failed cut removes the continuation again.
            var next = fields; next.eventID = ""; next.seriesID = ""; next.originalStart = ""; next.recurrent = false
            if removed { next.recurrence = [] } else if unchanged || fields.recurrence.isEmpty {
                let counted = rules.contains { $0.hasPrefix("RRULE:") && $0.contains("COUNT=") }
                next.recurrence = try Self.following(rules, before: counted ? occurrences(of: occurrence, before: oldStart) : 0)
            }
            next.meetURL = ""; next.addMeet = !occurrence.meetURL.isEmpty || fields.addMeet
            next.attendees = fields.attendees.filter { !$0.isSelf }
            let continuation = try save(next, replacing: nil), cut = Self.cut(rules, before: oldStart)
            do { _ = try write("PATCH", path, ["recurrence": cut], etag: json["etag"] as? String) } catch {
                // A lost answer may hide a cut that did apply: the continuation goes only when the series is read back uncut.
                guard (try? get(path, [:]))?["recurrence"] as? [String] == rules else { return continuation }
                try? delete(continuation); throw error
            }
            return continuation
        }
    }
    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws {
        guard scope != .this else { return try delete(occurrence) }
        let (json, path) = try master(occurrence)
        defer { windows[occurrence.calendarID] = nil; seriesRules[occurrence.seriesID] = nil }
        if scope == .all { _ = try write("DELETE", path, nil, etag: json["etag"] as? String); return }
        guard let start = CalendarDates.parse(occurrence.originalStart.isEmpty ? occurrence.start : occurrence.originalStart) else { return }
        _ = try write("PATCH", path, ["recurrence": Self.cut(json["recurrence"] as? [String] ?? occurrence.recurrence, before: start)], etag: json["etag"] as? String)
    }
    func existing(_ path: String) throws -> [String: Any] {
        let json = try get(path, [:])
        guard json["status"] as? String != "cancelled" else { throw CalendarFailure.conflict("El evento se borró en Google; no se ha vuelto a crear.") }
        return json
    }
    func delete(_ value: CalendarEvent) throws {
        _ = try write("DELETE", "/calendars/\(escape(value.calendarID))/events/\(escape(value.eventID))", nil, etag: etags[value.eventID])
        windows[value.calendarID]?.events.removeAll { $0.eventID == value.eventID }
        etags[value.eventID] = nil
    }
    func store(_ event: CalendarEvent, etag: String?) {
        etags[event.eventID] = etag
        // An answer that arrives while its event's DELETE is on its way keeps the version for it, not the block.
        guard windows[event.calendarID] != nil, deleting[event.eventID] == nil else { return }
        windows[event.calendarID]!.events.removeAll { $0.eventID == event.eventID }
        windows[event.calendarID]!.events.append(event)
    }

    func get(_ path: String, _ query: [String: String?]) throws -> [String: Any] { try write("GET", path, nil, etag: nil, query: query) }
    func write(_ method: String, _ path: String, _ body: [String: Any]?, etag: String?, query: [String: String?] = [:]) throws -> [String: Any] {
        var components = URLComponents(string: Self.base + path)!
        let items = query.compactMap { key, value in value.map { URLQueryItem(name: key, value: $0) } }
        if !items.isEmpty { components.queryItems = items }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!); request.httpMethod = method
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-Match") }
        let response = try session.send(request)
        switch response.status {
        case 200...299: return response.json
        case 409, 412: throw CalendarFailure.conflict("Conflicto: el evento cambió en Google; no se ha sobrescrito.")
        case 403 where (response.json["error"] as? [String: Any])?["status"] as? String == "PERMISSION_DENIED": throw CalendarFailure.permission
        case 404, 410: throw CalendarFailure.conflict("El evento ya no existe en Google.")
        case 429, 500...599, 403: throw CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.")
        default: throw CalendarFailure.invalid("Google rechazó el cambio (\(response.status)).")
        }
    }
    func escape(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~@"))) ?? text }

    func snapshot(_ item: [String: Any], calendarID: String) -> CalendarEvent? {
        guard let id = item["id"] as? String else { return nil }
        let start = item["start"] as? [String: Any] ?? [:], end = item["end"] as? [String: Any] ?? [:]
        guard let startDate = date(start), let endDate = date(end) else {
            return item["status"] as? String == "cancelled" ? {
                var value = CalendarEvent(eventID: id, calendarID: calendarID, title: "", start: "", end: ""); value.cancelled = true; return value
            }() : nil
        }
        var value = CalendarEvent(eventID: id, calendarID: calendarID, title: item["summary"] as? String ?? "Sin título",
            start: CalendarDates.text(startDate), end: CalendarDates.text(endDate))
        let role = calendarList?.first { $0.option.id == calendarID }?.role ?? "owner"
        let organizer = item["organizer"] as? [String: Any], attendees = item["attendees"] as? [[String: Any]] ?? []
        let privateValues = (item["extendedProperties"] as? [String: Any])?["private"] as? [String: String] ?? [:]
        value.externalID = item["iCalUID"] as? String ?? ""
        value.calendarTitle = calendarList?.first { $0.option.id == calendarID }?.option.title ?? ""
        value.seriesID = item["recurringEventId"] as? String ?? id
        value.originalStart = ((item["originalStartTime"] as? [String: Any]).flatMap(date)).map(CalendarDates.text) ?? ""
        value.notes = item["description"] as? String ?? ""
        value.url = privateValues["deepworkURL"] ?? ((item["source"] as? [String: Any])?["url"] as? String ?? "")
        value.location = item["location"] as? String ?? ""
        value.eventType = item["eventType"] as? String ?? ""
        value.allDay = start["date"] != nil
        value.recurrent = item["recurringEventId"] != nil || item["recurrence"] != nil
        value.lastModified = item["updated"] as? String ?? ""
        value.isOwn = organizer == nil || organizer?["self"] as? Bool == true
        value.editable = (role == "owner" || role == "writer") && (value.isOwn || item["guestsCanModify"] as? Bool == true)
        value.hasOtherAttendees = attendees.contains { $0["self"] as? Bool != true && $0["resource"] as? Bool != true }
        value.cancelled = item["status"] as? String == "cancelled"
        value.declined = attendees.contains { $0["self"] as? Bool == true && $0["responseStatus"] as? String == "declined" }
        value.colorID = item["colorId"] as? String ?? ""
        value.attendees = attendees.filter { $0["resource"] as? Bool != true }.compactMap { guest in
            guard let email = guest["email"] as? String else { return nil }
            return CalendarAttendee(email: email, name: guest["displayName"] as? String ?? "", status: guest["responseStatus"] as? String ?? "needsAction",
                                    organizer: guest["organizer"] as? Bool == true, isSelf: guest["self"] as? Bool == true)
        }
        let video = ((item["conferenceData"] as? [String: Any])?["entryPoints"] as? [[String: Any]])?.first { $0["entryPointType"] as? String == "video" }
        value.meetURL = video?["uri"] as? String ?? item["hangoutLink"] as? String ?? ""
        value.recurrence = item["recurrence"] as? [String] ?? []
        let reminders = item["reminders"] as? [String: Any]
        if reminders?["useDefault"] as? Bool == true { value.reminderMinutes = defaultReminders[calendarID] }
        else { value.reminderMinutes = (reminders?["overrides"] as? [[String: Any]])?.first { $0["method"] as? String == "popup" }?["minutes"] as? Int }
        return value
    }
    func date(_ value: [String: Any]) -> Date? {
        if let text = value["dateTime"] as? String { return CalendarDates.parse(text) }
        guard let text = value["date"] as? String else { return nil }
        let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = .current; formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }
}
