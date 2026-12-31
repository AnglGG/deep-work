import Foundation
import Network

/// Google Calendar through its API v3.
/// - Inbound sync uses `syncToken` (`singleEvents=false`, `fields` projection) with fast local RFC 5545 RRULE
///   expansion + selective `events.instances` fallback for exotic rules, eliminating 155-day refetches and N+1 rule GETs.
///   Falls back cleanly to windowed mode for minimal test doubles that omit `nextSyncToken`.
/// - Outbound mutations run off the main thread through `GoogleCalendarOutbox` (coalescing bursts, crash-durable 0600
///   disk persistence in production, idempotent `base32hex` creates, `If-Match` ETag chaining, exponential backoff with
///   `Retry-After` on 429/5xx, and monotonic generation guards against out-of-order responses).
/// - Zero main-thread network blocking when `loadsInBackground == true`, and zero `DispatchQueue.main.sync` calls.
final class GoogleCalendarBackend: CalendarBackend {
    static let base = "https://www.googleapis.com/calendar/v3"
    /// Projected Google Calendar API v3 `fields` parameter covering every field `snapshot(_:calendarID:)` reads.
    static let eventFields = "nextPageToken,nextSyncToken,items(id,etag,status,iCalUID,summary,description,location,colorId,start,end,organizer,attendees,conferenceData,hangoutLink,recurrence,recurringEventId,originalStartTime,reminders,extendedProperties,updated,eventType,guestsCanModify,source)"
    static let instanceFields = "nextPageToken,items(id,etag,status,iCalUID,summary,description,location,colorId,start,end,organizer,attendees,conferenceData,hangoutLink,recurrence,recurringEventId,originalStartTime,reminders,extendedProperties,updated,eventType,guestsCanModify,source)"
    static let listFields = "nextPageToken,nextSyncToken,items(id,summary,summaryOverride,accessRole,primary,deleted,hidden,defaultReminders)"

    struct Window { var range: CalendarRange, events: [CalendarEvent], checked: Date }
    private enum HTTPError: Error {
        case gone
        case rateLimited(retryAfter: TimeInterval?)
        case serverUnavailable(retryAfter: TimeInterval?)
    }

    let session: GoogleSession, clock: () -> Date, makeID: () -> String
    var onChange: () -> Void = {}
    var calendarList: [(option: CalendarOption, role: String)]? { didSet { if !restoring { persist() } } }
    var windows: [String: Window] = [:] { didSet { if !touchingChecks && !restoring { persist() } } }
    private var touchingChecks = false
    private var restoring = false

    /// SyncToken incremental state (per calendar): persisted in GoogleCalendarCache v2.
    var syncTokens: [String: String] = [:]
    var listSyncToken: String?
    /// Raw Google items (masters, standalone events, exception overrides including cancelled) keyed by calendarID -> eventID.
    var rawByCalendar: [String: GoogleRawMap] = [:] { didSet { expanded = [:] } }
    /// Selective `events.instances` cache for exotic RRULE masters that cannot be expanded locally.
    private var exoticInstances: [String: [String: (range: CalendarRange, events: [CalendarEvent])]] = [:] { didSet { expanded = [:] } }
    /// The ranges already expanded from the two above, emptied whenever they or the versions change: a redraw asks for the same days
    /// again, and expanding every series of a real calendar each time took 70 ms for two weeks.
    private struct Expansion: Hashable { var calendarID: String, start: Date, end: Date, timeZone: String }
    private var expanded: [Expansion: [CalendarEvent]] = [:]
    private var exoticLoading: Set<String> = []

    /// Versions of the events held in `windows`; mirrored under `stateLock` so background workers never call `main.sync`.
    var etags: [String: String] = [:] {
        didSet {
            guard etags != oldValue else { return }
            stateLock.withLock { sharedEtags = etags }
            expanded = [:] // The versions of the expanded occurrences left with the old copy: the next read puts them back.
            if !restoring { persist() }
        }
    }
    /// What a write sends as the version it replaces.
    var versions: [String: String] { stateLock.withLock { sharedEtags } }
    var pendingInserts: [String: String] = [:]
    var defaultReminders: [String: Int] { get { stateLock.withLock { reminderDefaults } } set { stateLock.withLock { reminderDefaults = newValue } } }
    var seriesRules: [String: [String]] { get { stateLock.withLock { rulesBySeries } } set { stateLock.withLock { rulesBySeries = newValue } } }
    private var reminderDefaults: [String: Int] = [:], rulesBySeries: [String: [String]] = [:]
    private var sharedEtags: [String: String] = [:], sharedChainTags: [String: String] = [:]
    /// By event, the versions this app has replaced one after the other with its own changes; the last is the one Google has.
    private var ownTags: [String: [String]] = [:]
    private var eventGeneration: [String: Int] = [:]
    private var appliedEventGeneration: [String: Int] = [:]
    private let stateLock = NSLock()

    /// Per event with background writes on their way (main thread).
    struct PendingWrite { var chainTag: String?; var settled: CalendarEvent?; var settledTag: String?; var shown: CalendarEvent; var count = 0; var generation = 0 }
    var pendingWrites: [String: PendingWrite] = [:] {
        didSet {
            stateLock.withLock {
                sharedChainTags = pendingWrites.compactMapValues(\.chainTag)
            }
        }
    }
    /// Events whose DELETE is on its way, out of their window until Google answers.
    var deleting: [String: CalendarEvent] = [:]
    /// Theirs in the copy the days are drawn from: Google says no and they are there again at once.
    private var deletingRecords: [String: GoogleRawRecord] = [:]
    /// Calendars to be read whole. Google refused something that this copy no longer has, or was closed without knowing: Google only tells what
    /// changes from now on, and what it kept as it was would never come back.
    private var unread: Set<String> = []
    /// Refused with nobody waiting for the answer, by `opID`.
    private var orphans: Set<String> = [], live: Set<String> = []
    /// Answered, and not yet noted on the main thread. Under `stateLock`.
    private var landing: [String: String] = [:]

    /// Durable persistent outbox + coalescing queue (disk-backed when `cacheDirectory != nil` or `durableOutbox == true`).
    var outbox: GoogleCalendarOutbox
    /// When true, transient offline / 5xx errors stay in the disk outbox and retry with backoff instead of reverting.
    var durableOutbox = false
    /// Coalescing window before dispatching a queued patch burst (0 for immediate unit tests, 0.08 s in production).
    var coalesceDelay: TimeInterval = 0
    /// Adaptive polling & network/wake recovery.
    var adaptivePolling = false
    var foregroundInterval: TimeInterval = 30
    var backgroundInterval: TimeInterval = 180
    private var isForeground = true
    private var networkOnline = true
    private var fixedPollInterval: TimeInterval?
    private var timer: Timer?
    private(set) var polling = false
    /// What was written from here and Google confirmed, in order. A reading that began before one of them does not know of it: it is put
    /// back over what it brings, or the block just made would leave the screen until the next one.
    private struct OwnWrite { let number: Int, calendarID: String, eventID: String, record: GoogleRawRecord?, was: String? }
    private var ownWrites: [OwnWrite] = [], ownWriteNumber = 0
    private func noteOwn(_ calendarID: String, _ eventID: String, _ record: GoogleRawRecord?) {
        ownWriteNumber += 1
        ownWrites.append(OwnWrite(number: ownWriteNumber, calendarID: calendarID, eventID: eventID, record: record, was: rawByCalendar[calendarID]?[eventID]?.etag))
        if ownWrites.count > 200 { ownWrites.removeFirst() }
    }
    private var lastSyncTrigger: Date = .distantPast
    private var pathMonitor: NWPathMonitor?
    private let syncQueue = DispatchQueue(label: "deepwork.google.sync", qos: .utility, attributes: .concurrent)

    /// In-memory completion callbacks keyed by `opID` (supports coalesced ops carrying multiple callbacks).
    private var opCallbacks: [String: [(Result<CalendarEvent?, Error>) -> Void]] = [:]
    private var outboxDraining = false
    private var outboxRetryTimer: DispatchWorkItem?

    /// Cache & background load tracking.
    private(set) var cache: GoogleCalendarCache?
    private var revalidating: Set<String> = [], listStale = false
    private var listCheckedAt: Date?
    var loadsInBackground = false
    private var listLoading = false, windowsLoading: Set<String> = []
    private var loadedOnce: Set<String> = []
    private var loadFailures: [String: (error: Error, at: Date)] = [:]
    private static let listLoad = "\u{0}list"

    let writes = DispatchQueue(label: "deepwork.google.writes", qos: .userInitiated)
    var savesInBackground: Bool { loadsInBackground }

    init(session: GoogleSession, clock: @escaping () -> Date = Date.init,
         makeID: @escaping () -> String = GoogleCalendarBackend.newID,
         outboxDirectory: URL? = nil) {
        self.session = session; self.clock = clock; self.makeID = makeID
        self.outbox = GoogleCalendarOutbox(directory: outboxDirectory)
        self.durableOutbox = outboxDirectory != nil
    }
    deinit {
        timer?.invalidate()
        pathMonitor?.cancel()
        outboxRetryTimer?.cancel()
    }

    // MARK: - Persistence & Restoration

    func restore(from cache: GoogleCalendarCache) {
        self.cache = cache
        let dir = cache.file.deletingLastPathComponent()
        outbox = GoogleCalendarOutbox(directory: dir)
        durableOutbox = true
        if let snapshot = cache.load(account: session.store.read() == .unreadable ? nil : session.account) {
            restoring = true
            session.savedAccount = snapshot.account
            calendarList = snapshot.calendars?.map { (option: $0.option, role: $0.role) }
            syncTokens = snapshot.syncTokens
            listSyncToken = snapshot.listSyncToken
            rawByCalendar = snapshot.rawByCalendar
            seriesRules = snapshot.seriesRules
            windows = snapshot.windows.mapValues { Window(range: CalendarRange(start: $0.start, end: $0.end), events: $0.events, checked: $0.checked) }
            etags = snapshot.etags
            defaultReminders = snapshot.reminders
            revalidating = Set(windows.keys).union(rawByCalendar.keys)
            loadedOnce = revalidating
            listStale = calendarList != nil
            restoring = false
        }
        if !outbox.isEmpty {
            applyOutboxOverlayToWindows()
            scheduleOutboxDrain(delay: 0)
        }
        // The copy on disk may be from before the refusal was known.
        let refused = outbox.allRefused
        orphans = Set(refused.map(\.opID))
        for id in Set(refused.map(\.calendarID)) { readWhole(id) }
    }
    private func readWhole(_ id: String) {
        unread.insert(id); syncTokens[id] = nil
        guard loadsInBackground else { windows[id] = nil; rawByCalendar[id] = nil; return }
        refreshCalendarInBackground(id)
    }

    func persist() {
        cache?.save { [weak self] in
            guard let self, !session.account.isEmpty else { return nil }
            return GoogleCalendarCache.Snapshot(
                account: session.account,
                calendars: calendarList?.map { .init(option: $0.option, role: $0.role) },
                windows: windows.mapValues { .init(start: $0.range.start, end: $0.range.end, events: $0.events, checked: $0.checked) },
                etags: etags, reminders: defaultReminders,
                syncTokens: syncTokens, listSyncToken: listSyncToken,
                rawByCalendar: rawByCalendar, seriesRules: seriesRules)
        }
    }

    var refreshing: Bool { listLoading || !windowsLoading.isEmpty }
    var unsent: Bool { !outbox.isEmpty || !pendingWrites.isEmpty }

    /// Google event ids: base32hex (a–v, 0–9), 5–1024 characters.
    static func newID() -> String {
        let alphabet = Array("0123456789abcdefghijklmnopqrstuv")
        return "de" + String((0..<24).map { _ in alphabet[Int.random(in: 0..<32)] })
    }

    // MARK: - Adaptive Polling, Network Recovery & Wake Triggers

    func startPolling(interval: TimeInterval, adaptive: Bool = false) {
        self.adaptivePolling = adaptive
        self.fixedPollInterval = adaptive ? nil : interval
        rescheduleTimer()
        if adaptive { startSystemTriggers() }
    }

    private func rescheduleTimer() {
        timer?.invalidate(); timer = nil
        guard networkOnline else { return }
        let interval = fixedPollInterval ?? (isForeground ? foregroundInterval : backgroundInterval)
        guard interval > 0 else { return }
        let scheduled = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.triggerSyncCycle()
        }
        scheduled.tolerance = min(interval / 10, 5)
        timer = scheduled
    }

    private func startSystemTriggers() {
        if pathMonitor == nil {
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let online = path.status == .satisfied
                DispatchQueue.main.async {
                    guard let self else { return }
                    let wasOffline = !self.networkOnline
                    self.networkOnline = online
                    self.rescheduleTimer()
                    if online && wasOffline {
                        self.scheduleOutboxDrain(delay: 0)
                        self.syncNow(force: true)
                    }
                }
            }
            monitor.start(queue: DispatchQueue(label: "deepwork.google.network", qos: .utility))
            pathMonitor = monitor
        }
    }

    func setForeground(_ foreground: Bool) {
        let changed = isForeground != foreground
        isForeground = foreground
        if adaptivePolling && changed { rescheduleTimer() }
        if foreground {
            scheduleOutboxDrain(delay: 0)
            syncNow(force: false)
        }
    }

    func syncNow(force: Bool = false) {
        let now = clock()
        if !force && now.timeIntervalSince(lastSyncTrigger) < 5 { return }
        lastSyncTrigger = now
        if !outbox.isEmpty {
            if session.connected { outbox.signedIn() }
            scheduleOutboxDrain(delay: 0)
        }
        triggerSyncCycle()
    }

    private func triggerSyncCycle() {
        guard !polling else { return }
        // Asked for before, and it did not come.
        if loadsInBackground { for id in unread { refreshCalendarInBackground(id) } }
        let calIDs = Set(windows.keys).union(rawByCalendar.keys).filter { !windowsLoading.contains($0) }
        guard !calIDs.isEmpty else { return }
        polling = true
        let currentWindows = windows
        let currentTokens = syncTokens
        let currentRaw = rawByCalendar, since = ownWriteNumber
        syncQueue.async { [weak self] in
            self?.pollParallel(calendarIDs: Array(calIDs), windows: currentWindows, tokens: currentTokens, rawMaps: currentRaw, since: since)
        }
    }

    // MARK: - Background Loader Helper

    private func pendingFailure(_ loads: [String]) throws {
        for load in loads {
            guard let failure = loadFailures[load] else { continue }
            if clock().timeIntervalSince(failure.at) < 10 { throw failure.error }
            loadFailures[load] = nil
        }
    }

    private func background(_ load: String, _ work: @escaping () throws -> () -> Void, finally done: @escaping () -> Void) {
        syncQueue.async {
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

    // MARK: - Calendar List (with calendarList syncToken)

    func calendars() throws -> [CalendarOption] {
        if let calendarList {
            let retry = loadFailures[Self.listLoad].map { clock().timeIntervalSince($0.at) >= 10 } ?? true
            let old = listCheckedAt.map { clock().timeIntervalSince($0) >= 300 } ?? true
            if listStale || old, loadsInBackground, !listLoading, retry {
                listLoading = true
                let token = listSyncToken, existing = calendarList
                background(Self.listLoad, {
                    let result = try self.loadList(syncToken: token, existing: existing)
                    return {
                        let sameList = self.calendarList.map { current in
                            current.count == result.list.count && zip(current, result.list).allSatisfy { $0.option == $1.option && $0.role == $1.role }
                        } ?? false
                        let sameToken = self.listSyncToken == result.nextSyncToken
                        self.listSyncToken = result.nextSyncToken
                        if !sameList || !sameToken { self.calendarList = result.list }
                        self.listStale = false
                        self.listCheckedAt = self.clock()
                    }
                }, finally: { self.listLoading = false })
            }
            return calendarList.map(\.option)
        }
        guard loadsInBackground else {
            let result = try loadList(syncToken: listSyncToken, existing: nil)
            calendarList = result.list; listSyncToken = result.nextSyncToken; listCheckedAt = clock()
            return result.list.map(\.option)
        }
        try pendingFailure([Self.listLoad])
        if !listLoading {
            listLoading = true
            background(Self.listLoad, {
                let result = try self.loadList(syncToken: nil, existing: nil)
                return {
                    self.calendarList = result.list
                    self.listSyncToken = result.nextSyncToken
                    self.listCheckedAt = self.clock()
                }
            }, finally: { self.listLoading = false })
        }
        throw CalendarFailure.loading
    }

    func loadList(syncToken: String? = nil, existing: [(option: CalendarOption, role: String)]? = nil) throws -> (list: [(option: CalendarOption, role: String)], nextSyncToken: String?) {
        var items: [[String: Any]] = [], page: String?, nextToken: String?
        do {
            repeat {
                var q: [String: String?] = ["maxResults": "250", "fields": Self.listFields, "pageToken": page]
                if let syncToken { q["syncToken"] = syncToken }
                let json = try getRaw("/users/me/calendarList", q)
                items += json["items"] as? [[String: Any]] ?? []
                page = json["nextPageToken"] as? String
                if page == nil, let tok = json["nextSyncToken"] as? String { nextToken = tok }
            } while page != nil
        } catch HTTPError.gone where syncToken != nil {
            return try loadList(syncToken: nil, existing: nil)
        }

        if syncToken != nil, let existing {
            var byID = Dictionary(existing.map { ($0.option.id, $0) }, uniquingKeysWith: { _, b in b })
            var order = existing.map(\.option.id)
            for item in items {
                guard let id = item["id"] as? String else { continue }
                if item["deleted"] as? Bool == true || item["hidden"] as? Bool == true {
                    byID[id] = nil; order.removeAll { $0 == id }
                    continue
                }
                if let mapped = mapCalendarItem(item) {
                    if byID[id] == nil { order.append(id) }
                    byID[id] = mapped
                }
            }
            return (order.compactMap { byID[$0] }, nextToken ?? syncToken)
        }
        return (items.compactMap(mapCalendarItem), nextToken)
    }

    private func mapCalendarItem(_ item: [String: Any]) -> (option: CalendarOption, role: String)? {
        guard let id = item["id"] as? String else { return nil }
        if let minutes = (item["defaultReminders"] as? [[String: Any]])?.first(where: { $0["method"] as? String == "popup" })?["minutes"] as? Int {
            defaultReminders[id] = minutes
        }
        let role = item["accessRole"] as? String ?? "reader"
        return (CalendarOption(id: id, title: item["summaryOverride"] as? String ?? item["summary"] as? String ?? id,
            source: "Google · " + session.account, writable: role == "owner" || role == "writer",
            isDefault: item["primary"] as? Bool == true), role)
    }

    // MARK: - Reading (0 Main-Thread Network Blocking in Background Mode)

    private func defaultRange(covering start: Date, end: Date) -> CalendarRange {
        let day = Calendar.current.startOfDay(for: clock())
        return CalendarRange(start: min(start, day.addingTimeInterval(-35 * 86400)), end: max(end, day.addingTimeInterval(120 * 86400)))
    }

    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        let covers = { (id: String) -> Bool in
            if self.rawByCalendar[id] != nil { return true }
            return self.windows[id].map { $0.range.start <= start && $0.range.end >= end } ?? false
        }
        let cold = loadsInBackground ? calendarIDs.filter {
            (windows[$0] == nil && rawByCalendar[$0] == nil && !loadedOnce.contains($0)) || (revalidating.contains($0) && !covers($0))
        } : []
        if !cold.isEmpty {
            try pendingFailure(cold)
            let wide = defaultRange(covering: start, end: end)
            for id in cold where windowsLoading.insert(id).inserted {
                let token = syncTokens[id], raw = rawByCalendar[id], since = ownWriteNumber
                background(id, {
                    let result = try self.fetchOrDelta(calendarID: id, range: wide, syncToken: token, existingRaw: raw)
                    let now = self.clock()
                    return { self.applyFetchResult(id, result, range: wide, checked: now, since: since) }
                }, finally: { self.windowsLoading.remove(id); self.revalidating.remove(id) })
            }
            throw CalendarFailure.loading
        }

        // Revalidate restored calendars in background (delta sync if syncToken is persisted!).
        for id in calendarIDs where loadsInBackground && revalidating.contains(id) && !windowsLoading.contains(id) {
            windowsLoading.insert(id)
            let wide = defaultRange(covering: start, end: end)
            let token = syncTokens[id], raw = rawByCalendar[id], since = ownWriteNumber
            background(id, {
                let result = try self.fetchOrDelta(calendarID: id, range: wide, syncToken: token, existingRaw: raw)
                let now = self.clock()
                return { self.applyFetchResult(id, result, range: wide, checked: now, since: since) }
            }, finally: { self.windowsLoading.remove(id); self.revalidating.remove(id) })
        }

        return try calendarIDs.flatMap { id -> [CalendarEvent] in
            // Fast path 1: SyncToken mode -> expand locally for ANY range (even +300d!) in < 2 ms, 0 HTTP!
            if let raw = rawByCalendar[id] {
                let key = Expansion(calendarID: id, start: start, end: end, timeZone: TimeZone.current.identifier)
                if let known = expanded[key] { return applyLocalPendingOverlay(known, calendarID: id).filter { overlaps($0, start, end) } }
                let requestedRange = CalendarRange(start: start, end: end)
                let exotic = exoticEventsFor(calendarID: id, masters: raw.index.exotic, range: requestedRange)
                let materialized = GoogleCalendarRecurrence.materialize(raw: raw, exotic: exotic, rangeStart: start, rangeEnd: end)
                // Keep etags for locally materialized instances accessible for immediate edits.
                stateLock.withLock { for (eid, tag) in materialized.etags where etags[eid] == nil { sharedEtags[eid] = tag } }
                // A series still waiting for Google's own occurrences is asked for again by the next read.
                if exoticCovered(calendarID: id, masters: raw.index.exotic, range: requestedRange) {
                    if expanded.count >= 12 { expanded = [:] }
                    expanded[key] = materialized.events
                }
                let overlaid = applyLocalPendingOverlay(materialized.events, calendarID: id)
                return overlaid.filter { overlaps($0, start, end) }
            }

            // Fast path 2: Legacy cached window covers range.
            if let window = windows[id], window.range.start <= start, window.range.end >= end {
                return applyLocalPendingOverlay(window.events, calendarID: id).filter { overlaps($0, start, end) }
            }

            // Non-blocking out-of-window navigation when loadsInBackground == true!
            let wide = defaultRange(covering: start, end: end)
            if loadsInBackground {
                let expanded = windows[id].map { CalendarRange(start: min($0.range.start, wide.start), end: max($0.range.end, wide.end)) } ?? wide
                if windowsLoading.insert(id).inserted {
                    let since = ownWriteNumber
                    background(id, {
                        let result = try self.fetchOrDelta(calendarID: id, range: expanded, syncToken: nil, existingRaw: nil)
                        let now = self.clock()
                        return { self.applyFetchResult(id, result, range: expanded, checked: now, since: since) }
                    }, finally: { self.windowsLoading.remove(id) })
                }
                let existing = windows[id]?.events ?? []
                return applyLocalPendingOverlay(existing, calendarID: id).filter { overlaps($0, start, end) }
            }

            // Synchronous mode (used by synchronous unit tests with background: false).
            let result = try fetchOrDelta(calendarID: id, range: wide, syncToken: syncTokens[id], existingRaw: rawByCalendar[id])
            applyFetchResult(id, result, range: wide, checked: clock(), since: ownWriteNumber)
            if let raw = rawByCalendar[id] {
                let exotic = exoticEventsFor(calendarID: id, masters: raw.index.exotic, range: CalendarRange(start: start, end: end))
                let materialized = GoogleCalendarRecurrence.materialize(raw: raw, exotic: exotic, rangeStart: start, rangeEnd: end)
                return applyLocalPendingOverlay(materialized.events, calendarID: id).filter { overlaps($0, start, end) }
            }
            return applyLocalPendingOverlay(windows[id]?.events ?? [], calendarID: id).filter { overlaps($0, start, end) }
        }
    }

    private func applyLocalPendingOverlay(_ events: [CalendarEvent], calendarID: String) -> [CalendarEvent] {
        var list = outbox.overlay(events, calendarID: calendarID)
        if !deleting.isEmpty { list.removeAll { deleting[$0.eventID] != nil } }
        for (eventID, pending) in pendingWrites {
            if pending.shown.calendarID == calendarID {
                list.removeAll { $0.eventID == eventID }
                if deleting[eventID] == nil { list.append(pending.shown) }
            } else if pending.settled?.calendarID == calendarID {
                list.removeAll { $0.eventID == eventID }
            }
        }
        return list
    }

    /// Returns cached selective `events.instances` for any exotic RRULE masters in `calendarID`,
    /// triggering a background fetch if `range` is not yet covered.
    private func exoticEventsFor(calendarID: String, masters: [String], range: CalendarRange) -> [String: [CalendarEvent]] {
        var result: [String: [CalendarEvent]] = [:]
        for masterID in masters {
            if let cached = exoticInstances[calendarID]?[masterID] {
                result[masterID] = cached.events
                if cached.range.start <= range.start && cached.range.end >= range.end { continue }
            }
            let key = "\(calendarID)|\(masterID)"
            let baseRange = defaultRange(covering: range.start, end: range.end)
            let prevRange = exoticInstances[calendarID]?[masterID]?.range
            let fetchRange = CalendarRange(
                start: min(range.start, min(baseRange.start, prevRange?.start ?? baseRange.start)),
                end: max(range.end, max(baseRange.end, prevRange?.end ?? baseRange.end))
            )
            if loadsInBackground {
                guard exoticLoading.insert(key).inserted else { continue }
                background("exotic:\(key)", {
                    let fetched = try self.fetchInstances(calendarID: calendarID, seriesID: masterID, range: fetchRange)
                    return {
                        self.exoticInstances[calendarID, default: [:]][masterID] = (fetchRange, fetched.events)
                        self.etags.merge(fetched.etags) { $1 }
                    }
                }, finally: { self.exoticLoading.remove(key) })
            } else if let fetched = try? fetchInstances(calendarID: calendarID, seriesID: masterID, range: fetchRange) {
                exoticInstances[calendarID, default: [:]][masterID] = (fetchRange, fetched.events)
                etags.merge(fetched.etags) { $1 }
                result[masterID] = fetched.events
            }
        }
        return result
    }

    private func exoticCovered(calendarID: String, masters: [String], range: CalendarRange) -> Bool {
        masters.allSatisfy { masterID in
            exoticInstances[calendarID]?[masterID].map { $0.range.start <= range.start && $0.range.end >= range.end } ?? false
        }
    }

    func overlaps(_ event: CalendarEvent, _ start: Date, _ end: Date) -> Bool {
        guard let s = CalendarDates.parse(event.start), let e = CalendarDates.parse(event.end) else { return false }
        return s < end && e > start || s == e && s >= start && s < end
    }

    // MARK: - SyncToken + Fallback Fetch Engine

    private struct FetchResult {
        var syncToken: String?
        var raw: GoogleRawMap?
        var exotic: [String: (range: CalendarRange, events: [CalendarEvent])] = [:]
        var events: [CalendarEvent]
        var etags: [String: String]
        var changed: Bool = true
        /// The token it asked from; nil: it read everything.
        var began: String?
        /// Asked only for what changed: what Google says was removed.
        var gone: Set<String> = []
    }

    /// Runs incremental `syncToken` delta if available (handling 410 Gone with clean full resync),
    /// or initial `singleEvents=false` sync (upgrading to `syncToken` mode whenever Google supplies `nextSyncToken`).
    private func fetchOrDelta(calendarID: String, range: CalendarRange, syncToken: String?, existingRaw: GoogleRawMap?) throws -> FetchResult {
        if let syncToken, var raw = existingRaw {
            do {
                var items: [[String: Any]] = [], page: String?, nextToken: String?
                repeat {
                    let json = try getRaw("/calendars/\(escape(calendarID))/events", [
                        "syncToken": syncToken, "maxResults": "2500", "fields": Self.eventFields, "pageToken": page
                    ])
                    items += json["items"] as? [[String: Any]] ?? []
                    page = json["nextPageToken"] as? String
                    if page == nil, let tok = json["nextSyncToken"] as? String { nextToken = tok }
                } while page != nil

                if items.isEmpty {
                    return FetchResult(syncToken: nextToken ?? syncToken, raw: raw, events: [], etags: [:], changed: false, began: syncToken)
                }
                var exotic: [String: (range: CalendarRange, events: [CalendarEvent])] = [:], gone: Set<String> = []
                for item in items {
                    guard let rec = rawRecord(item, calendarID: calendarID) else { continue }
                    if rec.isDeletedRoot {
                        raw[rec.event.eventID] = nil; gone.insert(rec.event.eventID)
                        // Also drop any cached overrides of a deleted master
                        raw.removeOverrides(of: rec.event.eventID)
                    } else {
                        raw[rec.event.eventID] = rec
                        if rec.isMaster {
                            seriesRules[rec.event.eventID] = rec.event.recurrence
                            if !GoogleCalendarRecurrence.canExpandLocally(rec.event.recurrence) {
                                let inst = try fetchInstances(calendarID: calendarID, seriesID: rec.event.eventID, range: range)
                                exotic[rec.event.eventID] = (range, inst.events)
                            }
                        }
                    }
                }
                let exoticMap = exotic.mapValues(\.events)
                let mat = GoogleCalendarRecurrence.materialize(raw: raw, exotic: exoticMap, rangeStart: range.start, rangeEnd: range.end)
                return FetchResult(syncToken: nextToken ?? syncToken, raw: raw, exotic: exotic, events: mat.events, etags: mat.etags, changed: true, began: syncToken, gone: gone)
            } catch HTTPError.gone {
                // 410 Gone: discard expired syncToken and run a clean full sync (atomic swap on caller).
                return try fetchFull(calendarID: calendarID, range: range)
            }
        }
        return try fetchFull(calendarID: calendarID, range: range)
    }

    private func fetchFull(calendarID: String, range: CalendarRange) throws -> FetchResult {
        var rawItems: [[String: Any]] = [], page: String?, nextToken: String?
        repeat {
            let json = try getRaw("/calendars/\(escape(calendarID))/events", [
                "singleEvents": "false", "showDeleted": "false", "maxResults": "2500",
                "fields": Self.eventFields, "pageToken": page
            ])
            rawItems += json["items"] as? [[String: Any]] ?? []
            page = json["nextPageToken"] as? String
            if page == nil, let tok = json["nextSyncToken"] as? String { nextToken = tok }
        } while page != nil

        // Real Google Calendar API v3 returns nextSyncToken -> enter incremental syncToken mode!
        if let nextToken {
            var records: [String: GoogleRawRecord] = [:]
            var exotic: [String: (range: CalendarRange, events: [CalendarEvent])] = [:]
            var allEtags: [String: String] = [:]
            for item in rawItems {
                guard let rec = rawRecord(item, calendarID: calendarID) else { continue }
                if rec.isDeletedRoot { continue }
                records[rec.event.eventID] = rec
                if let tag = rec.etag { allEtags[rec.event.eventID] = tag }
                if rec.isMaster {
                    seriesRules[rec.event.eventID] = rec.event.recurrence
                    if !GoogleCalendarRecurrence.canExpandLocally(rec.event.recurrence) {
                        let inst = try fetchInstances(calendarID: calendarID, seriesID: rec.event.eventID, range: range)
                        exotic[rec.event.eventID] = (range, inst.events)
                        allEtags.merge(inst.etags) { $1 }
                    }
                }
            }
            let raw = GoogleRawMap(records)
            let mat = GoogleCalendarRecurrence.materialize(raw: raw, exotic: exotic.mapValues(\.events), rangeStart: range.start, rangeEnd: range.end)
            allEtags.merge(mat.etags) { $1 }
            return FetchResult(syncToken: nextToken, raw: raw, exotic: exotic, events: mat.events, etags: allEtags, changed: true)
        }

        // Compatibility path for minimal test doubles without nextSyncToken (e.g. FakeGoogle):
        // Avoids a second HTTP call by parsing the returned items directly and fetching missing series rules once.
        var events: [CalendarEvent] = [], versions: [String: String] = [:]
        for item in rawItems {
            guard let event = snapshot(item, calendarID: calendarID), !event.cancelled else { continue }
            events.append(event); versions[event.eventID] = item["etag"] as? String
        }
        return FetchResult(syncToken: nil, raw: nil, events: rules(events), etags: versions, changed: true)
    }

    private func fetchInstances(calendarID: String, seriesID: String, range: CalendarRange) throws -> (events: [CalendarEvent], etags: [String: String]) {
        var events: [CalendarEvent] = [], versions: [String: String] = [:], page: String?
        repeat {
            let json = try getRaw("/calendars/\(escape(calendarID))/events/\(escape(seriesID))/instances", [
                "timeMin": CalendarDates.text(range.start), "timeMax": CalendarDates.text(range.end),
                "maxResults": "2500", "fields": Self.instanceFields, "pageToken": page
            ])
            for item in json["items"] as? [[String: Any]] ?? [] {
                guard let event = snapshot(item, calendarID: calendarID), !event.cancelled else { continue }
                events.append(event); versions[event.eventID] = item["etag"] as? String
            }
            page = json["nextPageToken"] as? String
        } while page != nil
        return (events, versions)
    }

    /// `since`: the own writes there were when it began.
    private func applyFetchResult(_ id: String, _ result: FetchResult, range: CalendarRange, checked: Date, since: Int) {
        if unread.contains(id) {
            // One that asked only for what changed: it does not know what is missing here.
            guard result.began == nil else { syncTokens[id] = nil; refreshCalendarInBackground(id); return }
            unread.remove(id)
        }
        var putBack = false
        // One with nothing new says so from where it asked: over a copy left further back by another, that token would skip what is missing.
        if let token = result.syncToken, result.changed || result.began == syncTokens[id] { syncTokens[id] = token }
        if !result.changed {
            touchingChecks = true
            windows[id]?.checked = checked
            touchingChecks = false
            loadedOnce.insert(id)
            return
        }
        if var raw = result.raw {
            var found: [String: GoogleRawRecord?] = [:]
            for own in ownWrites where own.number > since && own.calendarID == id {
                let there = raw[own.eventID], removed = own.record?.event.cancelled ?? true
                // One it brings in another version was changed after; Google's own hole in a series says more than ours.
                // Another reading may have brought it before its own answer came, and then `was` is not nil. Asked only for what changed, Google says
                // what was removed: missing without a word, and still here, this one is from before it. One that read everything cannot tell.
                let unheard = there == nil && result.began != nil && rawByCalendar[id]?[own.eventID] != nil
                    && result.gone.isDisjoint(with: [own.eventID, own.record?.event.seriesID ?? own.eventID])
                guard removed ? there?.event.cancelled != true : there?.etag == own.was || unheard else { continue }
                if found.index(forKey: own.eventID) == nil { found.updateValue(there, forKey: own.eventID) }
                raw[own.eventID] = own.record
            }
            // Something of here over what it brings: it may be what somebody changed after, and with its token Google would not tell it again.
            // The next one asks from where this one did; if this one read everything, everything is read again.
            putBack = found.contains { raw[$0.key] != $0.value }
            if putBack { syncTokens[id] = result.began }
            rawByCalendar[id] = raw
            for (mid, ex) in result.exotic { exoticInstances[id, default: [:]][mid] = ex }
            // Re-materialize with full exotic cache so untouched exotic masters stay populated.
            let combinedExotic = (exoticInstances[id] ?? [:]).mapValues(\.events)
            let mat = GoogleCalendarRecurrence.materialize(raw: raw, exotic: combinedExotic, rangeStart: range.start, rangeEnd: range.end)
            var mergedEtags = result.etags
            mergedEtags.merge(mat.etags) { $1 }
            publish(id, Window(range: range, events: mat.events, checked: checked), mergedEtags)
        } else {
            publish(id, Window(range: range, events: result.events, checked: checked), result.etags)
        }
        if putBack, result.began == nil { refreshCalendarInBackground(id) }
    }

    func publish(_ id: String, _ window: Window, _ versions: [String: String]) {
        // One change of `etags`, not one per event: each compares and copies them all.
        var tags = etags
        windows[id]?.events.forEach { tags[$0.eventID] = nil }
        var window = window; window.events.removeAll { deleting[$0.eventID] != nil }
        tags.merge(versions) { $1 }
        windows[id] = window; etags = tags; loadedOnce.insert(id)
        for (eventID, var pending) in pendingWrites where pending.shown.calendarID == id {
            pending.settled = window.events.first { $0.eventID == eventID }; pending.settledTag = versions[eventID]
            pendingWrites[eventID] = pending; store(pending.shown, etag: etags[eventID])
        }
        if !outbox.isEmpty { applyOutboxOverlayToWindows() }
    }

    private func applyOutboxOverlayToWindows() {
        for id in Array(windows.keys) {
            let current = windows[id]?.events ?? []
            let overlaid = outbox.overlay(current, calendarID: id)
            windows[id]?.events = overlaid
        }
    }

    /// Parallel incremental sync across all cached calendars; zero `DispatchQueue.main.sync` calls!
    private func pollParallel(calendarIDs: [String], windows currentWindows: [String: Window],
                              tokens currentTokens: [String: String], rawMaps currentRaw: [String: GoogleRawMap], since: Int) {
        let group = DispatchGroup()
        let resultsLock = NSLock()
        var updates: [(id: String, result: FetchResult, range: CalendarRange, checked: Date)] = []
        var touchOnly: [(id: String, checked: Date)] = []

        for id in calendarIDs {
            group.enter()
            syncQueue.async { [weak self] in
                defer { group.leave() }
                guard let self else { return }
                let range = currentWindows[id]?.range ?? self.defaultRange(covering: self.clock(), end: self.clock())

                // Path A: Incremental syncToken mode (real Google Calendar API v3)
                // (its token left aside: everything again).
                if let raw = currentRaw[id] {
                    guard let res = try? self.fetchOrDelta(calendarID: id, range: range, syncToken: currentTokens[id], existingRaw: raw) else { return }
                    let now = self.clock()
                    resultsLock.withLock {
                        if res.changed { updates.append((id, res, range, now)) }
                        else { touchOnly.append((id, now)); if res.syncToken != nil { updates.append((id, res, range, now)) } }
                    }
                    return
                }

                // Path B: Legacy non-syncToken mode (updatedMin probe with proper 410 Gone recovery!)
                guard let window = currentWindows[id] else { return }
                do {
                    let json = try self.getRaw("/calendars/\(self.escape(id))/events", [
                        "updatedMin": CalendarDates.text(window.checked.addingTimeInterval(-5)),
                        "showDeleted": "true", "maxResults": "1", "fields": "items(id)"
                    ])
                    let now = self.clock()
                    if (json["items"] as? [Any])?.isEmpty == false {
                        guard let fetched = try? self.fetchFull(calendarID: id, range: window.range) else { return }
                        resultsLock.withLock { updates.append((id, fetched, window.range, now)) }
                    } else {
                        resultsLock.withLock { touchOnly.append((id, now)) }
                    }
                } catch HTTPError.gone {
                    // 410 Gone on updatedMin: recover with a clean full sync instead of getting stuck!
                    guard let fetched = try? self.fetchFull(calendarID: id, range: window.range) else { return }
                    let now = self.clock()
                    resultsLock.withLock { updates.append((id, fetched, window.range, now)) }
                } catch {
                    return
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.polling = false
            var anyChanged = false
            for entry in touchOnly {
                self.touchingChecks = true
                self.windows[entry.id]?.checked = entry.checked
                self.touchingChecks = false
            }
            for entry in updates {
                self.applyFetchResult(entry.id, entry.result, range: entry.range, checked: entry.checked, since: since)
                if entry.result.changed { anyChanged = true }
            }
            if anyChanged { self.onChange() }
        }
    }

    // MARK: - Payload Encoding

    /// What a write sends. An edit sends only what it changes: the event may keep things the app does not read (rooms, attachments, other
    /// reminders, its visibility), and Google takes each list whole. `hours`: its times too, though they are the same.
    func body(_ value: CalendarEvent, replacing expected: CalendarEvent?, rule: [String]? = nil, hours: Bool = false) -> [String: Any] {
        let recurring = rule != nil || expected?.recurrent == true
        func time(_ text: String) -> [String: Any] {
            let date = CalendarDates.parse(text)!
            if value.allDay {
                return ["date": GoogleDateFormat.dayString(date), "dateTime": NSNull()]
            }
            var time: [String: Any] = ["dateTime": CalendarDates.text(date)]
            if recurring { time["timeZone"] = TimeZone.current.identifier }
            if expected?.allDay == true { time["date"] = NSNull() }
            return time
        }
        var body: [String: Any] = [:]
        if value.title != expected?.title { body["summary"] = value.title }
        if value.notes != expected?.notes { body["description"] = value.notes }
        let startsSeries = rule != nil && expected?.recurrent != true
        let moved = expected.map { $0.allDay != value.allDay || CalendarDates.parse($0.start) != CalendarDates.parse(value.start) || CalendarDates.parse($0.end) != CalendarDates.parse(value.end) } ?? true
        if hours || startsSeries || moved { body["start"] = time(value.start); body["end"] = time(value.end) }
        if value.url != expected?.url ?? "" { body["extendedProperties"] = ["private": ["deepworkURL": value.url.isEmpty ? NSNull() : value.url as Any]] }
        if value.colorID != expected?.colorID ?? "" { body["colorId"] = value.colorID.isEmpty ? NSNull() : value.colorID as Any }
        if value.location != expected?.location ?? "" { body["location"] = value.location }
        if value.attendees != expected?.attendees ?? [] {
            body["attendees"] = value.attendees.map { guest -> [String: Any] in
                var entry: [String: Any] = ["email": guest.email]
                if !guest.name.isEmpty { entry["displayName"] = guest.name }
                if guest.status != "needsAction" { entry["responseStatus"] = guest.status }
                if guest.organizer { entry["organizer"] = true }
                return entry
            }
        }
        // Asked for by the change before, it may be there or not: another request would be another link, and to have none it is taken away. One that
        // is there and is wanted again stays: its going never left.
        let asked = expected?.addMeet == true
        if value.addMeet && value.meetURL.isEmpty, !asked, expected?.meetURL.isEmpty != false {
            body["conferenceData"] = ["createRequest": ["requestId": makeID(), "conferenceSolutionKey": ["type": "hangoutsMeet"]]]
        } else if value.meetURL.isEmpty, !value.addMeet, asked || expected?.meetURL.isEmpty == false { body["conferenceData"] = NSNull() }
        if let rule { body["recurrence"] = rule }
        if let expected, expected.reminderMinutes != value.reminderMinutes { body["reminders"] = Self.reminders(value.reminderMinutes) }
        return body
    }

    /// Taking away tells nobody, and it is said so: what Google does when it is not asked is its own business.
    static let untold: [String: String?] = ["sendUpdates": "none"]
    /// `tells`: he agreed (`agreed`). nil: a write queued by a version that did not ask.
    func query(_ value: CalendarEvent, replacing expected: CalendarEvent?, tells: Bool?) -> [String: String?] {
        var query: [String: String?] = ["conferenceDataVersion": "1"]
        guard let tells else {
            if !value.attendees.isEmpty || expected?.attendees.isEmpty == false { query["sendUpdates"] = "all" }
            return query
        }
        // Another calendar is told by its own request (`moveQuery`).
        var value = value; if let expected { value.calendarID = expected.calendarID }
        if value.shared || expected?.shared == true { query["sendUpdates"] = tells && value.guestsTold(over: expected) > 0 ? "all" : "none" }
        return query
    }
    /// Taking it to another calendar: they hear of it here, unless the change that went before has just told them.
    func moveQuery(_ value: CalendarEvent, from expected: CalendarEvent, tells: Bool?) -> [String: String?] {
        guard let tells, value.shared || expected.shared else { return ["destination": value.calendarID] }
        return ["destination": value.calendarID, "sendUpdates": tells && query(value, replacing: expected, tells: tells)["sendUpdates"] != "all" ? "all" : "none"]
    }

    /// The door of every write: one its guests would be told about goes no further unless he agreed to it. The yes stays here.
    static func agreed(_ value: inout CalendarEvent, over expected: CalendarEvent?, scope: CalendarScope = .this) throws -> Bool {
        let yes = value.tellsGuests; value.tellsGuests = false
        guard yes || value.guestsTold(over: expected, scope: scope) == 0 else {
            throw CalendarFailure.invalid("No se ha guardado: «\(value.title)» tiene invitados y Google les escribiría.")
        }
        return yes
    }

    /// A list that does change goes with what the app does not read of the one Google has: the other reminders and the booked rooms.
    static func whole(_ body: [String: Any], over there: @autoclosure () throws -> [String: Any]) rethrows -> [String: Any] {
        guard body["reminders"] != nil || body["attendees"] != nil else { return body }
        var body = body
        let there = try there()
        if var next = body["reminders"] as? [String: Any], var others = (there["reminders"] as? [String: Any])?["overrides"] as? [[String: Any]] {
            // «Sin aviso» is none of them on screen; another time changes the one the app shows.
            let new = next["overrides"] as? [Any] ?? []
            if new.isEmpty { others.removeAll { $0["method"] as? String == "popup" } }
            else if let read = others.firstIndex(where: { $0["method"] as? String == "popup" }) { others.remove(at: read) }
            next["overrides"] = new + others; body["reminders"] = next
        }
        if let guests = body["attendees"] as? [[String: Any]] {
            body["attendees"] = guests + (there["attendees"] as? [[String: Any]] ?? []).filter { $0["resource"] as? Bool == true }
        }
        return body
    }

    static func reminders(_ minutes: Int?) -> [String: Any] {
        ["useDefault": false, "overrides": minutes.map { [["method": "popup", "minutes": $0]] } ?? [] as [Any]]
    }

    // MARK: - Synchronous Write Paths (kept for synchronous tests / fallback)

    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        let plan = try planSave(value, replacing: expected)
        return try finishSave(plan, send(plan))
    }

    struct SavePlan {
        let value: CalendarEvent, expected: CalendarEvent?, startsSeries: Bool, moves: Bool, tells: Bool
        let body: [String: Any], query: [String: String?], etag: String?, insertKey: String?
    }
    struct SaveAnswer { var patched: [String: Any]?, json: [String: Any]?, failure: Error? }

    // MARK: - Background Non-Blocking Outbound Pipeline (Outbox + Coalescing + Generation Guard)

    func saveInBackground(_ value: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        let plan: SavePlan
        do { plan = try planSave(value, replacing: expected) } catch {
            DispatchQueue.main.async { completion(.failure(error)) }; return
        }
        guard let expected else {
            // Unreplaced save routed through createShown
            do {
                _ = try createShown(value, completion: completion)
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
            return
        }
        guard !splitAway(expected) else { DispatchQueue.main.async { completion(.failure(Self.stillGoing)) }; return }
        saveShown(plan, expected, completion)
    }

    func saveShown(_ plan: SavePlan, _ expected: CalendarEvent, _ completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        let id = expected.eventID
        var shown = plan.value
        shown.eventID = id; shown.seriesID = expected.seriesID; shown.originalStart = expected.originalStart
        shown.recurrent = expected.recurrent || plan.startsSeries
        if plan.moves {
            shown.calendarTitle = calendarList?.first { $0.option.id == plan.value.calendarID }?.option.title ?? shown.calendarTitle
        }

        let gen = outbox.nextGeneration()
        stateLock.withLock { eventGeneration[id] = gen }

        var pending = pendingWrites[id] ?? PendingWrite(chainTag: plan.etag, settled: expected, settledTag: plan.etag, shown: shown, generation: gen)
        pending.count += 1; pending.shown = shown; pending.generation = gen
        pendingWrites[id] = pending

        if plan.moves {
            windows[expected.calendarID]?.events.removeAll { $0.eventID == id }
            rawByCalendar[expected.calendarID]?[id] = nil
        }
        store(shown, etag: etags[id])

        let op = GoogleOutboxOp(opID: UUID().uuidString, kind: .patch, calendarID: expected.calendarID, eventID: id,
                                generation: gen, event: shown, expected: expected, expectedEtag: plan.etag,
                                scope: nil, createdAt: clock(), tells: plan.tells)
        enqueueOutboxOp(op, delay: coalesceDelay) { result in
            switch result {
            case .success(let event): completion(.success(event ?? shown))
            case .failure(let error): completion(.failure(error))
            }
        }
    }

    func createInBackground(_ value: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent? {
        try createShown(value, completion: completion)
    }

    func createShown(_ value: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent {
        let plan = try planSave(value, replacing: nil)
        guard let id = plan.body["id"] as? String else { throw CalendarFailure.invalid("Bloque no válido.") }
        var shown = plan.value
        shown.eventID = id; shown.seriesID = id; shown.isOwn = true; shown.editable = true; shown.recurrent = !value.recurrence.isEmpty
        shown.calendarTitle = calendarList?.first { $0.option.id == value.calendarID }?.option.title ?? ""

        let gen = outbox.nextGeneration()
        stateLock.withLock { eventGeneration[id] = gen }

        var pending = pendingWrites[id] ?? PendingWrite(chainTag: nil, settled: nil, settledTag: nil, shown: shown, generation: gen)
        pending.count += 1; pending.shown = shown; pending.generation = gen
        pendingWrites[id] = pending
        // The queue tries again by itself. Kept, the same block made again after removing it took the id of the removed one, that Google never frees.
        if let key = plan.insertKey, durableOutbox { pendingInserts[key] = nil }
        store(shown, etag: nil)

        let op = GoogleOutboxOp(opID: UUID().uuidString, kind: .create, calendarID: value.calendarID, eventID: id,
                                generation: gen, event: shown, expected: nil, expectedEtag: nil,
                                scope: nil, createdAt: clock(), tells: plan.tells)
        enqueueOutboxOp(op, delay: 0) { result in
            switch result {
            case .success(let event): completion(.success(event ?? shown))
            case .failure(let error): completion(.failure(error))
            }
        }
        return shown
    }

    func deleteInBackground(_ value: CalendarEvent, completion: @escaping (Error?) -> Void) throws {
        deleteShown(value, completion: completion)
    }

    func deleteShown(_ value: CalendarEvent, completion: @escaping (Error?) -> Void) {
        guard !splitAway(value) else { DispatchQueue.main.async { completion(Self.stillGoing) }; return }
        let id = value.eventID
        let gen = outbox.nextGeneration()
        stateLock.withLock { eventGeneration[id] = gen }
        deleting[id] = windows[value.calendarID]?.events.first { $0.eventID == id } ?? value
        windows[value.calendarID]?.events.removeAll { $0.eventID == id }
        deletingRecords[id] = rawByCalendar[value.calendarID]?[id]
        rawByCalendar[value.calendarID]?[id] = nil

        let op = GoogleOutboxOp(opID: UUID().uuidString, kind: .delete, calendarID: value.calendarID, eventID: id,
                                generation: gen, event: value, expected: value, expectedEtag: etags[id],
                                scope: nil, createdAt: clock())
        enqueueOutboxOp(op, delay: 0) { result in
            switch result {
            case .success: completion(nil)
            case .failure(let error): completion(error)
            }
        }
    }

    /// Nothing goes over a series that is still being split or removed, nor splits one with a change on its way: «Este y los siguientes» leaves its
    /// later days in another series, and the next change, made over the old one, would leave those days twice. Two «Todos» follow each other, unless both move it: said over the old hours, they would add up.
    private func seriesFree(_ id: String, whole: Bool, moves: Bool = false) throws {
        guard outbox.snapshotAll().contains(where: { op in
            (op.kind == .saveSeries || op.kind == .deleteSeries) && op.expected?.seriesID == id && !(whole && op.kind == .saveSeries && op.scope == CalendarScope.all.rawValue && !(moves && op.expected.map { Self.moves($0, to: op.event) } == true))
        }) else { return }
        throw Self.stillGoing
    }
    private static let stillGoing = CalendarFailure.unavailable("El cambio anterior de esta serie aún no ha llegado a Google. Repite este cuando llegue.")
    /// A day that a «Este y los siguientes» on its way takes out of its series, or removes: a change of it alone would go where it no longer is.
    private func splitAway(_ day: CalendarEvent) -> Bool {
        func first(_ event: CalendarEvent) -> Date? { CalendarDates.parse(event.originalStart.isEmpty ? event.start : event.originalStart) }
        // Also when it was cut to stop repeating, and that day reads already as one alone.
        guard !day.seriesID.isEmpty, let at = first(day) else { return false }
        return outbox.snapshotAll().contains { op in
            guard op.kind == .saveSeries || op.kind == .deleteSeries, op.scope == CalendarScope.following.rawValue, let from = op.expected, from.seriesID == day.seriesID, let cut = first(from) else { return false }
            return at >= cut
        }
    }

    func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope> {
        Set(CalendarScope.allCases.filter { scope in
            guard scope != .this else { return splitAway(occurrence) }
            return (try? seriesFree(occurrence.seriesID, whole: fields != nil && scope == .all, moves: fields.map { Self.moves(occurrence, to: $0) } ?? false)) == nil
        })
    }
    private static func moves(_ event: CalendarEvent, to fields: CalendarEvent) -> Bool {
        event.allDay != fields.allDay || CalendarDates.parse(event.start) != CalendarDates.parse(fields.start) || CalendarDates.parse(event.end) != CalendarDates.parse(fields.end)
    }
    func saveSeriesInBackground(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope,
                                completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> Bool {
        if scope == .this {
            saveInBackground(fields, replacing: occurrence, completion: completion)
            return true
        }
        try seriesFree(occurrence.seriesID, whole: scope == .all, moves: Self.moves(occurrence, to: fields))
        var fields = fields
        let tells = try Self.agreed(&fields, over: occurrence, scope: scope)
        let gen = outbox.nextGeneration()
        stateLock.withLock { eventGeneration[occurrence.seriesID] = gen }

        // Optimistic immediate UI update (0 ms main-thread block!)
        var optimistic = fields
        optimistic.eventID = occurrence.eventID; optimistic.seriesID = occurrence.seriesID; optimistic.originalStart = occurrence.originalStart
        optimistic.recurrent = !fields.recurrence.isEmpty
        if fields.calendarID != occurrence.calendarID {
            windows[occurrence.calendarID]?.events.removeAll { $0.seriesID == occurrence.seriesID }
        }
        store(optimistic, etag: etags[occurrence.eventID])

        let op = GoogleOutboxOp(opID: UUID().uuidString, kind: .saveSeries, calendarID: occurrence.calendarID, eventID: occurrence.eventID,
                                generation: gen, event: fields, expected: occurrence, expectedEtag: etags[occurrence.eventID],
                                scope: scope.rawValue, createdAt: clock(), tells: tells)
        enqueueOutboxOp(op, delay: 0) { result in
            switch result {
            case .success(let event): completion(.success(event ?? optimistic))
            case .failure(let error): completion(.failure(error))
            }
        }
        return true
    }

    func deleteSeriesInBackground(_ occurrence: CalendarEvent, scope: CalendarScope,
                                  completion: @escaping (Error?) -> Void) throws -> Bool {
        if scope == .this {
            deleteShown(occurrence, completion: completion)
            return true
        }
        try seriesFree(occurrence.seriesID, whole: false)
        let gen = outbox.nextGeneration()
        stateLock.withLock { eventGeneration[occurrence.seriesID] = gen }

        // Optimistically remove matching occurrences immediately
        if scope == .all {
            windows[occurrence.calendarID]?.events.removeAll { $0.seriesID == occurrence.seriesID }
            rawByCalendar[occurrence.calendarID]?.removeOverrides(of: occurrence.seriesID)
            rawByCalendar[occurrence.calendarID]?[occurrence.seriesID] = nil
        } else if let cutStart = CalendarDates.parse(occurrence.originalStart.isEmpty ? occurrence.start : occurrence.originalStart) {
            windows[occurrence.calendarID]?.events.removeAll { ev in
                ev.seriesID == occurrence.seriesID
                    && (CalendarDates.parse(ev.originalStart.isEmpty ? ev.start : ev.originalStart).map { $0 >= cutStart } ?? false)
            }
        }

        let op = GoogleOutboxOp(opID: UUID().uuidString, kind: .deleteSeries, calendarID: occurrence.calendarID, eventID: occurrence.eventID,
                                generation: gen, event: occurrence, expected: occurrence, expectedEtag: etags[occurrence.eventID],
                                scope: scope.rawValue, createdAt: clock())
        enqueueOutboxOp(op, delay: 0) { result in
            switch result {
            case .success: completion(nil)
            case .failure(let error): completion(error)
            }
        }
        return true
    }

    // MARK: - Outbox Enqueue & Worker Loop

    private func enqueueOutboxOp(_ op: GoogleOutboxOp, delay: TimeInterval,
                                 callback: @escaping (Result<CalendarEvent?, Error>) -> Void) {
        // Over the version of an answer that has just come: it goes to disk with it.
        var op = op; op.steps = [CalendarAsker.step]
        if op.kind == .create { op.instead = CalendarAsker.instead }
        stateLock.withLock { if let own = ownTags[op.eventID], op.expectedEtag.map(own.contains) ?? true { op.expectedEtag = own.last } }
        let outcome = outbox.enqueue(op)
        switch outcome {
        case .queued(let stored):
            opCallbacks[stored.opID, default: []].append(callback)
            scheduleOutboxDrain(delay: delay)
        case .coalesced(let merged, let replacedID):
            let prior = opCallbacks.removeValue(forKey: replacedID) ?? []
            opCallbacks[merged.opID] = prior + [callback]
            // Account for coalesced count in pendingWrites so settle() balances cleanly.
            if var pending = pendingWrites[op.eventID], op.kind == .patch {
                pending.count = max(1, pending.count - 1)
                pendingWrites[op.eventID] = pending
            }
            scheduleOutboxDrain(delay: delay)
        case .cancelled(let cancelledID):
            // Queued create + delete cancelled before hitting network: 0 HTTP calls!
            let prior = opCallbacks.removeValue(forKey: cancelledID) ?? []
            deleting.removeValue(forKey: op.eventID); deletingRecords[op.eventID] = nil
            pendingWrites[op.eventID] = nil
            etags[op.eventID] = nil
            DispatchQueue.main.async {
                prior.forEach { $0(.success(nil)) }
                callback(.success(nil))
            }
        }
    }

    func scheduleOutboxDrain(delay: TimeInterval = 0) {
        guard !outboxDraining else { return }
        outboxRetryTimer?.cancel()
        if delay <= 0 {
            outboxDraining = true
            writes.async { [weak self] in self?.drainOutboxLoop() }
        } else {
            let item = DispatchWorkItem { [weak self] in
                guard let self, !self.outboxDraining else { return }
                self.outboxDraining = true
                self.writes.async { [weak self] in self?.drainOutboxLoop() }
            }
            outboxRetryTimer = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func drainOutboxLoop() {
        while true {
            guard let op = outbox.claimNext(now: clock()) else {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.outboxDraining = false
                    // Asked now and not above: what arrived meanwhile was told that somebody was already at it.
                    if !self.outbox.isEmpty { self.scheduleOutboxDrain(delay: self.outbox.wait(now: self.clock()) ?? 0) }
                }
                return
            }

            let execResult = executeOutboxOp(op)
            stateLock.withLock { landing[op.opID] = op.eventID }
            switch execResult {
            case .done(let event, let newTag, let rawUpdated, let refreshCalIDs):
                outbox.completeInFlight(op.opID, tag: newTag)
                if let newTag {
                    stateLock.withLock {
                        ownTags[op.eventID] = ((ownTags[op.eventID] ?? op.expectedEtag.map { [$0] } ?? []) + [newTag]).suffix(20)
                        sharedEtags[op.eventID] = newTag
                        sharedChainTags[op.eventID] = newTag
                    }
                }
                DispatchQueue.main.async { [weak self] in
                    self?.finishOutboxOpSuccess(op, event: event, newTag: newTag, rawUpdated: rawUpdated, refreshCalIDs: refreshCalIDs)
                }

            case .transientRetry(let retryAfter, let underlyingError):
                // HTTP 429 always backs off (up to 4 attempts in non-durable mode; persistent across restarts in durable mode).
                let is429: Bool = { if case HTTPError.rateLimited = underlyingError { return true }; return false }()
                let canRetry = durableOutbox || (is429 && op.attempts < 3)
                if canRetry {
                    defer { stateLock.withLock { landing[op.opID] = nil } }
                    let requeued = outbox.requeueInFlight(op.opID, retryAfter: retryAfter, now: clock())
                    if case CalendarFailure.permission = underlyingError {
                        outbox.waitForSession(op.opID)
                        // Signed in again while it was failing.
                        if session.connected { outbox.signedIn(); continue }
                    }
                    let wait = requeued?.nextRetryAt.map { max(0.02, $0.timeIntervalSince(clock())) } ?? 0.5
                    if durableOutbox && !networkOnline {
                        // Offline: pause draining until NWPathMonitor or focus wakes us up.
                        DispatchQueue.main.async { [weak self] in self?.outboxDraining = false }
                        return
                    }
                    // Sleep briefly on the dedicated background writes queue for short retries, or schedule timer for longer backoffs.
                    if wait <= 1.0 {
                        Thread.sleep(forTimeInterval: wait)
                        continue
                    } else {
                        DispatchQueue.main.async { [weak self] in
                            self?.outboxDraining = false
                            // What was asked for while this ended was not heard: the queue is looked at again, and says how long to wait.
                            self?.scheduleOutboxDrain(delay: 0)
                        }
                        return
                    }
                }
                outbox.completeInFlight(op.opID)
                let reported: Error = {
                    if let f = underlyingError as? CalendarFailure { return f }
                    return CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.")
                }()
                DispatchQueue.main.async { [weak self] in
                    self?.finishOutboxOpFailure(op, error: reported)
                }

            case .permanentFailure(let error):
                // It is kept to be read later, when «Sin permiso» would send him to macOS, that has nothing to do with it.
                let reason = if case CalendarFailure.permission = error { "Google no deja escribir en ese calendario." } else { error.localizedDescription }
                let spared = outbox.refuseInFlight(op.opID, reason: reason)
                DispatchQueue.main.async { [weak self] in
                    self?.finishOutboxOpFailure(op, error: error, spared: spared)
                }
            }
        }
    }

    private enum OpExecResult {
        case done(event: CalendarEvent?, newTag: String?, rawUpdated: [(calID: String, record: GoogleRawRecord?)], refreshCalIDs: [String])
        case transientRetry(retryAfter: TimeInterval?, error: Error)
        case permanentFailure(Error)
    }

    /// Runs purely on `writes` background queue — NEVER touches main-thread properties or calls `main.sync`.
    private func executeOutboxOp(_ op: GoogleOutboxOp) -> OpExecResult {
        // The version this change was made over; if that one was already replaced by an earlier change of here, its own. Never just the last one
        // seen: Google's could be there by now, and it would be written over.
        let currentTag: String? = stateLock.withLock {
            guard let own = ownTags[op.eventID], let seen = op.expectedEtag else { return ownTags[op.eventID]?.last ?? op.expectedEtag ?? sharedChainTags[op.eventID] ?? sharedEtags[op.eventID] }
            return own.contains(seen) ? own.last : seen
        }
        do {
            switch op.kind {
            case .create:
                var bodyDict = self.body(op.event, replacing: nil, rule: op.event.recurrence.isEmpty ? nil : op.event.recurrence)
                bodyDict["id"] = op.eventID
                bodyDict["reminders"] = Self.reminders(op.event.reminderMinutes)
                let q = self.query(op.event, replacing: nil, tells: op.tells)
                let json = try createIdempotent(calendarID: op.calendarID, body: bodyDict, query: q)
                guard var ev = snapshot(json, calendarID: op.calendarID) else {
                    return .permanentFailure(CalendarFailure.unavailable("Google devolvió un evento no válido."))
                }
                if ev.recurrence.isEmpty, let rules = seriesRules[ev.seriesID] { ev.recurrence = rules }
                let tag = json["etag"] as? String
                let raw = rawRecord(json, calendarID: op.calendarID)
                let refresh = !op.event.recurrence.isEmpty ? [op.calendarID] : []
                return .done(event: ev, newTag: tag, rawUpdated: [(op.calendarID, raw)], refreshCalIDs: refresh)

            case .patch:
                let expected = op.expected
                let startsSeries = expected?.recurrent != true && !op.event.recurrence.isEmpty
                let moves = expected.map { $0.calendarID != op.event.calendarID } ?? false
                let bodyDict = self.body(op.event, replacing: expected, rule: startsSeries ? op.event.recurrence : nil)
                let q = self.query(op.event, replacing: expected, tells: op.tells)
                let path = "/calendars/\(escape(op.calendarID))/events/\(escape(op.eventID))"
                var json: [String: Any]
                // There and back before it left: nothing to say to Google, nor a version to argue about.
                if bodyDict.isEmpty { json = try existing(path) } else {
                do { json = try writeRaw("PATCH", path, Self.whole(bodyDict, over: existing(path)), etag: currentTag, query: q) } catch CalendarFailure.conflict(let text) {
                    // Sent before and its answer lost: the version that changed is this one's own.
                    guard op.attempts > 0, !startsSeries, case let there = try existing(path), let now = snapshot(there, calendarID: op.calendarID), Self.same(now, op.event),
                          has(there, bodyDict.filter { $0.key == "conferenceData" }) else { throw CalendarFailure.conflict(text) }
                    json = there
                }
                }
                if moves {
                    json = try writeRaw("POST", "/calendars/\(escape(op.calendarID))/events/\(escape(op.eventID))/move",
                                        nil, etag: nil, query: moveQuery(op.event, from: expected ?? op.event, tells: op.tells))
                }
                guard var ev = snapshot(json, calendarID: op.event.calendarID) else {
                    return .permanentFailure(CalendarFailure.unavailable("Google devolvió un evento no válido."))
                }
                if ev.recurrence.isEmpty, let rules = seriesRules[ev.seriesID] { ev.recurrence = rules }
                if startsSeries { seriesRules[ev.seriesID] = ev.recurrence }
                let tag = json["etag"] as? String
                let raw = rawRecord(json, calendarID: op.event.calendarID)
                var updates: [(String, GoogleRawRecord?)] = [(op.event.calendarID, raw)]
                if moves { updates.append((op.calendarID, nil)) }
                let refresh = startsSeries ? (moves ? [op.calendarID, op.event.calendarID] : [op.calendarID]) : []
                // Nothing was sent: a version that somebody else made meanwhile is not ours to write over.
                return .done(event: ev, newTag: bodyDict.isEmpty && !moves ? currentTag ?? tag : tag, rawUpdated: updates, refreshCalIDs: refresh)

            case .delete:
                let path = "/calendars/\(escape(op.calendarID))/events/\(escape(op.eventID))"
                do { _ = try writeRaw("DELETE", path, nil, etag: currentTag, query: Self.untold) } catch HTTPError.gone {} // Already so: an answer that got lost, or removed there.
                return .done(event: nil, newTag: nil, rawUpdated: [(op.calendarID, Self.hole(op.event))], refreshCalIDs: [])

            case .saveSeries:
                guard let occ = op.expected, let scope = op.scope.flatMap(CalendarScope.init(rawValue:)) else {
                    return .permanentFailure(CalendarFailure.invalid("Serie no válida."))
                }
                let result = try executeSaveSeriesHTTP(op.event, occurrence: occ, scope: scope, newID: op.opID.lowercased().filter { $0.isHexDigit }, tells: op.tells,
                                                        from: op.seriesStart.flatMap(CalendarDates.parse)) { [outbox] in outbox.aim(op.opID, from: $0) }
                let refresh = result.destCalendar != occ.calendarID ? [occ.calendarID, result.destCalendar] : [occ.calendarID]
                return .done(event: result.event, newTag: result.etag, rawUpdated: [], refreshCalIDs: refresh)

            case .deleteSeries:
                guard let occ = op.expected, let scope = op.scope.flatMap(CalendarScope.init(rawValue:)) else {
                    return .permanentFailure(CalendarFailure.invalid("Serie no válida."))
                }
                try executeDeleteSeriesHTTP(occ, scope: scope)
                return .done(event: nil, newTag: nil, rawUpdated: [], refreshCalIDs: [occ.calendarID])
            }
        } catch HTTPError.rateLimited(let retryAfter) {
            return .transientRetry(retryAfter: retryAfter, error: HTTPError.rateLimited(retryAfter: retryAfter))
        } catch HTTPError.serverUnavailable(let retryAfter) {
            return .transientRetry(retryAfter: retryAfter, error: HTTPError.serverUnavailable(retryAfter: retryAfter))
        } catch HTTPError.gone {
            return .permanentFailure(CalendarFailure.conflict("El evento ya no existe en Google."))
        } catch let failure as CalendarFailure {
            if case .unavailable = failure { return .transientRetry(retryAfter: nil, error: failure) }
            // Signed out (the access was revoked or is missing): the change waits on disk until Ángel reconnects,
            // never lost. A refusal while connected (a calendar he cannot write) still fails at once.
            if case .permission = failure, !session.connected { return .transientRetry(retryAfter: 60, error: failure) }
            return .permanentFailure(failure)
        } catch {
            return .permanentFailure(error)
        }
    }

    /// What is left of a removed day of a series, as Google keeps it: without it the rule draws the day again. nil: not one of a series.
    private static func hole(_ day: CalendarEvent) -> GoogleRawRecord? {
        guard !day.originalStart.isEmpty, !day.seriesID.isEmpty, day.seriesID != day.eventID else { return nil }
        var day = day; day.cancelled = true; day.recurrence = []
        return GoogleRawRecord(event: day, etag: nil, timeZone: nil)
    }

    /// Google has what this change asked for.
    private static func same(_ there: CalendarEvent, _ asked: CalendarEvent) -> Bool {
        there.title == asked.title && CalendarDates.parse(there.start) == CalendarDates.parse(asked.start) && CalendarDates.parse(there.end) == CalendarDates.parse(asked.end)
            && there.notes == asked.notes && there.url == asked.url && there.colorID == asked.colorID && there.location == asked.location
            && there.reminderMinutes == asked.reminderMinutes && Set(there.attendees.map(\.email)) == Set(asked.attendees.map(\.email))
    }

    /// Google has all this change sends; of the rest it says nothing.
    private func has(_ json: [String: Any], _ change: [String: Any]) -> Bool {
        func parts(_ rules: Any?) -> Set<Set<String>> { Set((rules as? [String] ?? []).map { Set($0.split(whereSeparator: { ";:".contains($0) }).map(String.init)) }) }
        func people(_ list: Any?) -> Set<String> { Set((list as? [[String: Any]] ?? []).filter { $0["resource"] as? Bool != true }.compactMap { ($0["email"] as? String)?.lowercased() }) }
        func popup(_ value: Any?) -> Int? { ((value as? [String: Any])?["overrides"] as? [[String: Any]] ?? []).first { $0["method"] as? String == "popup" }?["minutes"] as? Int }
        func link(_ value: Any?) -> String { ((value as? [String: Any])?["private"] as? [String: Any])?["deepworkURL"] as? String ?? "" }
        return change.allSatisfy { key, asked in
            let there = json[key]
            switch key {
            case "start", "end":
                guard let asked = asked as? [String: Any], let there = there as? [String: Any] else { return false }
                return date(asked) == date(there) && (asked["date"] is String) == (there["date"] is String)
            case "recurrence": return parts(asked) == parts(there)
            case "attendees": return people(asked) == people(there)
            // The calendar's own reminders are not in the list, and they do sound. Of several, the first is the one the app shows.
            case "reminders": return (there as? [String: Any])?["useDefault"] as? Bool != true && popup(asked) == popup(there)
            // Asked for a Meet, or for none.
            case "conferenceData": return (asked is NSNull) == (there == nil || there is NSNull)
            case "extendedProperties": return link(asked) == link(there)
            default: return (asked as? String ?? "") == (there as? String ?? "")
            }
        }
    }

    private func finishOutboxOpSuccess(_ op: GoogleOutboxOp, event: CalendarEvent?, newTag: String?,
                                       rawUpdated: [(calID: String, record: GoogleRawRecord?)], refreshCalIDs: [String]) {
        let callbacks = opCallbacks.removeValue(forKey: op.opID) ?? []
        stateLock.withLock { landing[op.opID] = nil }
        let latestGen = stateLock.withLock { eventGeneration[op.eventID] ?? 0 }
        let isStale = op.generation < (stateLock.withLock { appliedEventGeneration[op.eventID] ?? 0 })

        if !isStale {
            stateLock.withLock { appliedEventGeneration[op.eventID] = op.generation }
            // Update raw syncToken store cleanly so local expansion stays up to date immediately.
            for (calID, record) in rawUpdated {
                var record = record
                if let hole = record?.event, hole.cancelled {
                    // Google's own, if it came first; ours is found by the hours of the series, though that day had others.
                    if let there = rawByCalendar[calID]?[op.eventID], there.event.cancelled { record = there }
                    else if let master = rawByCalendar[calID]?.index.masters[hole.seriesID] { record?.event.allDay = master.allDay }
                }
                noteOwn(calID, op.eventID, record)
                if rawByCalendar[calID] != nil { rawByCalendar[calID]?[op.eventID] = record }
            }
        }

        switch op.kind {
        case .create, .patch:
            if var pending = pendingWrites[op.eventID] {
                pending.count = max(0, pending.count - 1)
                if let event, !isStale {
                    pending.chainTag = newTag; pending.settled = event; pending.settledTag = newTag
                }
                settle(op.eventID, pending, calendarID: event?.calendarID ?? op.event.calendarID)
            } else if let event, !isStale && op.generation >= latestGen {
                store(event, etag: newTag)
            }
        case .delete:
            deleting.removeValue(forKey: op.eventID); deletingRecords[op.eventID] = nil
            // A move folded into its removal never gets an answer of its own: kept, the block came back to the screen.
            pendingWrites[op.eventID] = nil; etags[op.eventID] = nil
        case .saveSeries, .deleteSeries:
            seriesRules[op.expected?.seriesID ?? op.event.seriesID] = nil
        }

        // Non-blocking background refresh for series changes (never wipes window into sync main-thread refetch!).
        for calID in Set(refreshCalIDs) {
            refreshCalendarInBackground(calID)
        }

        callbacks.forEach { $0(.success(event)) }
        onChange()
    }

    /// What Google refused with nobody left to answer: the app was closed since it was asked. While its calendar has not been read again nobody
    /// hears of it: what is taken back with it is looked for here, and made again if it is missing.
    var refusals: [CalendarRefusal] {
        outbox.untold.filter { orphans.contains($0.opID) && !unread.contains($0.calendarID) }.map { op in
            let change: CalendarRefusal.Change = switch op.kind { case .create: .create; case .patch, .saveSeries: .change; case .delete, .deleteSeries: .remove }
            return CalendarRefusal(id: op.opID, change: change, event: op.event, before: op.expected, reason: op.refused ?? "", steps: op.steps ?? [""], copies: op.copies ?? [], live: live.contains(op.opID))
        }
    }
    func keepRefusal(_ id: String, for steps: [String]) { outbox.keepRefusal(id, for: steps) }
    /// Also between Google's answer and what it changes here.
    func waits(_ eventID: String) -> Bool { stateLock.withLock { landing.values.contains(eventID) } || outbox.snapshotAll().contains { $0.eventID == eventID } }
    var queueProblem: String? { outbox.problem }

    /// `spared`: what was not made because this was refused (`refuseInFlight`).
    private func finishOutboxOpFailure(_ op: GoogleOutboxOp, error: Error, spared: [GoogleOutboxOp] = []) {
        let callbacks = opCallbacks.removeValue(forKey: op.opID) ?? []
        stateLock.withLock { landing[op.opID] = nil }
        // A gesture of his is said at once, but perhaps to nobody: whoever draws it forgets it once it has been in front of him.
        if !callbacks.isEmpty { if (op.steps ?? [""]) == [""] { orphans.insert(op.opID); live.insert(op.opID) } else { outbox.keepRefusal(op.opID, for: []) } }
        switch op.kind {
        case .create, .patch:
            if var pending = pendingWrites[op.eventID] {
                pending.count = max(0, pending.count - 1)
                if let expected = op.expected, op.event.calendarID != expected.calendarID {
                    windows[op.event.calendarID]?.events.removeAll { $0.eventID == op.eventID }
                }
                settle(op.eventID, pending, calendarID: op.expected?.calendarID ?? op.calendarID)
            }
        case .delete:
            // Back as Google has it: a move folded into the removal did not happen either.
            let removed = deleting.removeValue(forKey: op.eventID), pending = pendingWrites.removeValue(forKey: op.eventID)
            if let back = pending?.settled ?? removed, pending != nil || etags[op.eventID] != nil { store(back, etag: pending?.settledTag ?? etags[op.eventID]) }
            if let record = deletingRecords.removeValue(forKey: op.eventID), rawByCalendar[op.calendarID] != nil, rawByCalendar[op.calendarID]?[op.eventID] == nil {
                rawByCalendar[op.calendarID]?[op.eventID] = record
            }
            readWhole(op.calendarID)
            for copy in spared {
                pendingWrites[copy.eventID] = nil; etags[copy.eventID] = nil
                windows[copy.event.calendarID]?.events.removeAll { $0.eventID == copy.eventID }
                let there = pending?.settled ?? removed ?? op.event
                opCallbacks.removeValue(forKey: copy.opID)?.forEach { $0(.success(there)) }
            }
        case .deleteSeries: readWhole(op.calendarID)
        case .saveSeries:
            // Re-sync the calendar cleanly in background to restore server state.
            refreshCalendarInBackground(op.calendarID)
        }
        // Asked for before the app was closed: how it was is only in Google now.
        if callbacks.isEmpty { orphans.insert(op.opID); readWhole(op.calendarID) }
        callbacks.forEach { $0(.failure(error)) }
        onChange()
    }

    private func refreshCalendarInBackground(_ id: String) {
        guard loadsInBackground else {
            // In synchronous mode, invalidate so next read fetches fresh data.
            if rawByCalendar[id] != nil, let tok = syncTokens[id],
               let res = try? fetchOrDelta(calendarID: id, range: windows[id]?.range ?? defaultRange(covering: clock(), end: clock()), syncToken: tok, existingRaw: rawByCalendar[id]) {
                applyFetchResult(id, res, range: windows[id]?.range ?? defaultRange(covering: clock(), end: clock()), checked: clock(), since: ownWriteNumber)
            } else {
                windows[id] = nil
            }
            return
        }
        let range = windows[id]?.range ?? defaultRange(covering: clock(), end: clock())
        let token = syncTokens[id], raw = rawByCalendar[id], since = ownWriteNumber
        guard windowsLoading.insert(id).inserted else { return }
        background(id, {
            let result = try self.fetchOrDelta(calendarID: id, range: range, syncToken: token, existingRaw: raw)
            let now = self.clock()
            return { self.applyFetchResult(id, result, range: range, checked: now, since: since) }
        }, finally: { self.windowsLoading.remove(id) })
    }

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

    // MARK: - Save Plan & Synchronous Helpers

    func planSave(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> SavePlan {
        var value = value
        let tells = try Self.agreed(&value, over: expected)
        let startsSeries = expected?.recurrent != true && !value.recurrence.isEmpty
        let moves = expected.map { $0.calendarID != value.calendarID } ?? false
        if moves, expected?.recurrent == true {
            throw CalendarFailure.invalid("Una sola repetición no cambia de calendario: elige «Todos» o «Este y los siguientes».")
        }
        var body = self.body(value, replacing: expected, rule: startsSeries ? value.recurrence : nil)
        let query = self.query(value, replacing: expected, tells: tells)
        guard let expected else {
            let key = [value.calendarID, value.url.isEmpty ? value.title + "|" + value.start + "|" + value.end : value.url].joined(separator: "|")
            let retry = pendingInserts[key].flatMap { pendingWrites[$0] == nil && deleting[$0] == nil ? $0 : nil }
            let id = retry ?? makeID(); pendingInserts[key] = id
            body["id"] = id
            body["reminders"] = Self.reminders(value.reminderMinutes)
            return SavePlan(value: value, expected: nil, startsSeries: startsSeries, moves: moves, tells: tells, body: body, query: query, etag: nil, insertKey: key)
        }
        let tag = etags[expected.eventID] ?? stateLock.withLock { sharedEtags[expected.eventID] }
        return SavePlan(value: value, expected: expected, startsSeries: startsSeries, moves: moves, tells: tells, body: body, query: query, etag: tag, insertKey: nil)
    }

    func send(_ plan: SavePlan) -> SaveAnswer {
        var answer = SaveAnswer()
        if let expected = plan.expected {
            do {
                let path = "/calendars/\(escape(expected.calendarID))/events/\(escape(expected.eventID))"
                let json = try write("PATCH", path, Self.whole(plan.body, over: existing(path)), etag: plan.etag, query: plan.query)
                answer.patched = json; answer.json = json
                if plan.moves { answer.json = try move(expected.eventID, from: expected.calendarID, query: moveQuery(plan.value, from: expected, tells: plan.tells)) }
            } catch { answer.json = nil; answer.failure = error }
        } else {
            do { answer.json = try create(calendarID: plan.value.calendarID, body: plan.body, query: plan.query) } catch { answer.failure = error }
        }
        return answer
    }

    func finishSave(_ plan: SavePlan, _ answer: SaveAnswer) throws -> CalendarEvent {
        let value = plan.value
        if let expected = plan.expected {
            if answer.patched != nil, plan.startsSeries {
                if !loadsInBackground { windows[expected.calendarID] = nil }
                else { refreshCalendarInBackground(expected.calendarID) }
            }
            if let failure = answer.failure {
                if let patched = answer.patched, let event = snapshot(patched, calendarID: expected.calendarID) { store(event, etag: patched["etag"] as? String) }
                throw failure
            }
            if plan.moves {
                windows[expected.calendarID]?.events.removeAll { $0.eventID == expected.eventID }
                rawByCalendar[expected.calendarID]?[expected.eventID] = nil
                if plan.startsSeries {
                    if !loadsInBackground { windows[value.calendarID] = nil }
                    else { refreshCalendarInBackground(value.calendarID) }
                }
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
        if rawByCalendar[value.calendarID] != nil, let rec = rawRecord(json, calendarID: value.calendarID) {
            rawByCalendar[value.calendarID]?[event.eventID] = rec
        }
        store(event, etag: json["etag"] as? String)
        return event
    }

    func move(_ eventID: String, from calendarID: String, query: [String: String?]) throws -> [String: Any] {
        try write("POST", "/calendars/\(escape(calendarID))/events/\(escape(eventID))/move", nil, etag: nil, query: query)
    }

    func create(calendarID: String, body: [String: Any], query: [String: String?] = [:]) throws -> [String: Any] {
        let path = "/calendars/\(escape(calendarID))/events", id = body["id"] as! String
        do { return try write("POST", path, body, etag: nil, query: query) } catch CalendarFailure.unavailable {
            do { return try write("POST", path, body, etag: nil, query: query) } catch CalendarFailure.conflict { return try existing(path + "/" + id) }
        } catch CalendarFailure.conflict { return try existing(path + "/" + id) }
    }

    private func createIdempotent(calendarID: String, body: [String: Any], query: [String: String?] = [:]) throws -> [String: Any] {
        let path = "/calendars/\(escape(calendarID))/events", id = body["id"] as! String
        do {
            return try writeRaw("POST", path, body, etag: nil, query: query)
        } catch CalendarFailure.conflict {
            return try existing(path + "/" + id)
        } catch HTTPError.serverUnavailable(let ra) {
            if durableOutbox { throw HTTPError.serverUnavailable(retryAfter: ra) }
            // Single immediate retry in non-durable mode (matches existing lost-response behavior).
            do { return try writeRaw("POST", path, body, etag: nil, query: query) }
            catch CalendarFailure.conflict { return try existing(path + "/" + id) }
        } catch CalendarFailure.unavailable {
            if durableOutbox { throw CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.") }
            do { return try writeRaw("POST", path, body, etag: nil, query: query) }
            catch CalendarFailure.conflict { return try existing(path + "/" + id) }
        }
    }

    // MARK: - Series (BloqueGestos 6)

    var editsOccurrences: Bool { true }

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

    static func cut(_ rules: [String], before start: Date) -> [String] {
        let until = GoogleDateFormat.untilString(start.addingTimeInterval(-1))
        return rules.map { line in
            guard line.hasPrefix("RRULE:") else { return line }
            let parts = line.dropFirst(6).split(separator: ";").filter { !$0.hasPrefix("UNTIL=") && !$0.hasPrefix("COUNT=") }
            return "RRULE:" + (parts + ["UNTIL=" + until]).joined(separator: ";")
        }
    }

    /// It ends before `day`.
    static func over(_ rules: [String], by day: Date) -> Bool {
        let limit = GoogleDateFormat.untilString(day)
        let lines = rules.filter { $0.hasPrefix("RRULE:") }
        return !lines.isEmpty && lines.allSatisfy { rule in
            guard let end = rule.dropFirst(6).split(separator: ";").first(where: { $0.hasPrefix("UNTIL=") })?.dropFirst(6) else { return false }
            return String(end) < String(limit.prefix(end.count))
        }
    }
    /// Already cut there. By its end alone: Google gives the parts of a rule back in its own order, and a weekly one never reads as it was written.
    static func ends(_ rules: [String], as cut: [String], allDay: Bool) -> Bool {
        func ends(_ lines: [String]) -> [String] {
            lines.filter { $0.hasPrefix("RRULE:") }.map { line in
                let end = line.dropFirst(6).split(separator: ";").first { $0.hasPrefix("UNTIL=") }.map(String.init) ?? ""
                return allDay ? String(end.prefix(14)) : end
            }
        }
        return ends(rules) == ends(cut)
    }
    static func following(_ rules: [String], before: Int) -> [String] {
        rules.map { line in
            guard line.hasPrefix("RRULE:") else { return line }
            return "RRULE:" + line.dropFirst(6).split(separator: ";").map { part in
                guard part.hasPrefix("COUNT="), let count = Int(part.dropFirst(6)) else { return String(part) }
                return "COUNT=\(max(1, count - before))"
            }.joined(separator: ";")
        }
    }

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

    /// Thread-safe HTTP execution for `.all` and `.following` series edits (used by both sync `saveSeries` and background outbox).
    /// `newID`: the series «Este y los siguientes» makes always has the same id for the same change, kept in the outbox: closed half way or
    /// with an answer lost, it goes on from where it was instead of making another.
    private func executeSaveSeriesHTTP(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope, newID: String? = nil, tells: Bool?,
                                       from first: Date? = nil, aims: (Date) -> Void = { _ in }) throws -> (event: CalendarEvent, etag: String?, destCalendar: String) {
        let (json, path) = try master(occurrence)
        let rules = json["recurrence"] as? [String] ?? occurrence.recurrence
        let calendarID = occurrence.calendarID
        guard let oldStart = CalendarDates.parse(occurrence.originalStart.isEmpty ? occurrence.start : occurrence.originalStart),
              let newStart = CalendarDates.parse(fields.start), let newEnd = CalendarDates.parse(fields.end) else {
            throw CalendarFailure.invalid("Intervalo no válido.")
        }
        let removed = fields.recurrence.isEmpty && !occurrence.recurrence.isEmpty
        let unchanged = fields.recurrence == occurrence.recurrence
        switch scope {
        case .all:
            guard let masterStart = date(json["start"] as? [String: Any] ?? [:]) else {
                throw CalendarFailure.unavailable("Google devolvió una serie no válida.")
            }
            // Tried again, it may be there already: the hours are counted from where the series was the first time, never from where this left it.
            if first == nil { aims(masterStart) }
            var whole = fields
            if !removed {
                let shifted = (first ?? masterStart).addingTimeInterval(newStart.timeIntervalSince(CalendarDates.parse(occurrence.start) ?? oldStart))
                whole.start = CalendarDates.text(shifted); whole.end = CalendarDates.text(shifted.addingTimeInterval(newEnd.timeIntervalSince(newStart)))
            }
            let moved = removed || fields.allDay != occurrence.allDay || newStart != CalendarDates.parse(occurrence.start) || newEnd != CalendarDates.parse(occurrence.end)
            // Its first day is not this one: with the same hours there is nothing to say about them.
            if !moved { whole.start = occurrence.start; whole.end = occurrence.end }
            let rule = removed ? [] : unchanged || fields.recurrence.isEmpty ? nil : fields.recurrence, asking = query(whole, replacing: occurrence, tells: tells)
            let change = body(whole, replacing: occurrence, rule: rule, hours: moved), goes = fields.calendarID != calendarID, moving = moveQuery(whole, from: occurrence, tells: tells)
            // Its answer was lost: written again, its guests would hear of it twice.
            let made = first != nil && has(json, change)
            if !made, let first, moved, !removed, masterStart != first, masterStart != CalendarDates.parse(whole.start) {
                throw CalendarFailure.conflict("La serie cambió en Google mientras tanto; no se ha tocado.")
            }
            // Whom he saw is whom he agreed to write to, or left out: anybody else in the series is neither.
            if tells == true, !made && asking["sendUpdates"] == "all" || goes && moving["sendUpdates"] == "all" || !made && change["attendees"] != nil {
                let seen = Set((occurrence.attendees + fields.attendees).map { $0.email.lowercased() })
                if let other = snapshot(json, calendarID: calendarID)?.attendees.first(where: { !$0.isSelf && !seen.contains($0.email.lowercased()) }) {
                    throw CalendarFailure.conflict("En la serie «\(occurrence.title)» también está \(other.email), que no salía en ese día. No se ha cambiado: ábrela en otro día y repítelo.")
                }
            }
            var sent = json
            if !made { sent = try writeRaw("PATCH", path, Self.whole(change, over: json), etag: json["etag"] as? String, query: asking) }
            if goes { sent = try writeRaw("POST", "/calendars/\(escape(calendarID))/events/\(escape(occurrence.seriesID))/move", nil, etag: nil, query: moving) }
            guard let event = snapshot(sent, calendarID: fields.calendarID) else {
                throw CalendarFailure.unavailable("Google devolvió un evento no válido.")
            }
            return (event, sent["etag"] as? String, fields.calendarID)
        default:
            var next = fields; next.eventID = ""; next.seriesID = ""; next.originalStart = ""; next.recurrent = false
            let contID = newID ?? makeID(); var done: [String: Any]?
            if let newID {
                // Not there is an answer; no answer is not, and it is asked again later.
                do { done = try existing("/calendars/\(escape(next.calendarID))/events/\(escape(newID))") } catch CalendarFailure.conflict {
                    // Split at an earlier day by a change the screen has not read yet: cut again here it would grow back to this day.
                    if Self.over(rules, by: oldStart) { throw CalendarFailure.conflict("Esta serie ya acaba antes de ese día. Espera a que se actualice y repítelo.") }
                }
            }
            if removed { next.recurrence = [] } else if done == nil, unchanged || fields.recurrence.isEmpty {
                let counted = rules.contains { $0.hasPrefix("RRULE:") && $0.contains("COUNT=") }
                next.recurrence = try Self.following(rules, before: counted ? occurrences(of: occurrence, before: oldStart) : 0)
            }
            // Another series, another link; none if he takes it away.
            next.meetURL = ""; next.addMeet = !fields.meetURL.isEmpty || fields.addMeet
            next.attendees = fields.attendees.filter { !$0.isSelf }
            var nextBody = self.body(next, replacing: nil, rule: next.recurrence.isEmpty ? nil : next.recurrence)
            nextBody["id"] = contID
            nextBody["reminders"] = Self.whole(["reminders": Self.reminders(next.reminderMinutes)], over: json)["reminders"]
            // The new series goes on with what the app does not read of the one it comes from.
            for key in ["visibility", "transparency", "guestsCanModify", "guestsCanInviteOthers", "guestsCanSeeOtherGuests", "attachments"] { nextBody[key] = json[key] }
            if next.reminderMinutes == occurrence.reminderMinutes, let same = json["reminders"] { nextBody["reminders"] = same }
            let rooms = (json["attendees"] as? [[String: Any]] ?? []).filter { $0["resource"] as? Bool == true && $0["responseStatus"] as? String != "declined" }
            var asking = self.query(next, replacing: nil, tells: tells)
            if nextBody["attachments"] != nil { asking["supportsAttachments"] = "true" }
            var contJSON = try done ?? createIdempotent(calendarID: next.calendarID, body: nextBody, query: asking)
            guard var continuation = snapshot(contJSON, calendarID: next.calendarID) else {
                throw CalendarFailure.unavailable("Google devolvió un evento no válido.")
            }
            let cut = Self.cut(rules, before: oldStart)
            // Of the series, not of this day, which may have been made one of all day by itself.
            let days = (json["start"] as? [String: Any])?["date"] != nil
            if !Self.ends(rules, as: cut, allDay: days) {
                do {
                    _ = try writeRaw("PATCH", path, ["recurrence": cut], etag: json["etag"] as? String, query: ["sendUpdates": "none"])
                } catch {
                    let now = (try? get(path, [:]))?["recurrence"] as? [String]
                    // Cut after all: only the answer was lost.
                    if now.map({ Self.ends($0, as: cut, allDay: days) }) != true {
                        // It is tried again, with this same new series: nothing is taken back.
                        if newID != nil, now == nil || Self.passes(error) { throw Self.passes(error) ? error : CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.") }
                        guard now != nil else { return (continuation, contJSON["etag"] as? String, next.calendarID) }
                        let told = asking["sendUpdates"] == "all", gone = try? writeRaw("DELETE", "/calendars/\(escape(continuation.calendarID))/events/\(escape(continuation.eventID))", nil, etag: contJSON["etag"] as? String,
                                             query: told ? ["sendUpdates": "all"] : Self.untold)
                        // Only those this same change had invited, and he hears of it.
                        guard told, gone != nil else { throw error }
                        throw CalendarFailure.conflict(((error as? LocalizedError)?.errorDescription ?? "Google no aceptó el cambio.") + " Sus invitados recibieron la invitación, y se les ha avisado de que no vale.")
                    }
                }
            }
            do {
                if let booked = try book(rooms, in: contJSON, calendarID: next.calendarID), let event = snapshot(booked, calendarID: next.calendarID) { contJSON = booked; continuation = event }
            } catch where newID == nil {}
            return (continuation, contJSON["etag"] as? String, next.calendarID)
        }
    }

    /// The rooms are asked for once the old series has let go of those days: before, it would be the one that has them taken. The guests
    /// were told when it was made. Read again first: Google may have touched it meanwhile, to make its Meet.
    private func book(_ rooms: [[String: Any]], in made: [String: Any], calendarID: String) throws -> [String: Any]? {
        guard !rooms.isEmpty, let id = made["id"] as? String else { return nil }
        let path = "/calendars/\(escape(calendarID))/events/\(escape(id))", asked = rooms.compactMap { $0["email"] as? String }
        var failure: Error?
        for _ in 0..<3 {
            do {
                let there = try existing(path), guests = there["attendees"] as? [[String: Any]] ?? []
                // Asked for already: only the answer was lost.
                let missing = asked.filter { room in !guests.contains { $0["email"] as? String == room } }
                if missing.isEmpty { return there }
                return try writeRaw("PATCH", path, ["attendees": guests + missing.map { ["email": $0, "resource": true] }], etag: there["etag"] as? String, query: ["sendUpdates": "none"])
            } catch { failure = error }
        }
        // Without network it is tried again; a room that Google refuses is not asked for for ever.
        if let failure, Self.passes(failure) { throw failure }
        return nil
    }
    /// It may go well later: Google does not answer, or asks for calm.
    private static func passes(_ error: Error) -> Bool {
        switch error {
        case HTTPError.rateLimited, HTTPError.serverUnavailable, CalendarFailure.unavailable: true
        default: false
        }
    }

    private func executeDeleteSeriesHTTP(_ occurrence: CalendarEvent, scope: CalendarScope) throws {
        let (json, path) = try master(occurrence)
        if scope == .all {
            _ = try writeRaw("DELETE", path, nil, etag: json["etag"] as? String, query: Self.untold)
            return
        }
        guard let start = CalendarDates.parse(occurrence.originalStart.isEmpty ? occurrence.start : occurrence.originalStart) else { return }
        _ = try writeRaw("PATCH", path, ["recurrence": Self.cut(json["recurrence"] as? [String] ?? occurrence.recurrence, before: start)], etag: json["etag"] as? String, query: Self.untold)
    }

    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        guard scope != .this else { return try save(fields, replacing: occurrence) }
        var fields = fields
        let tells = try Self.agreed(&fields, over: occurrence, scope: scope), calendarID = occurrence.calendarID
        defer {
            seriesRules[occurrence.seriesID] = nil
            if loadsInBackground {
                refreshCalendarInBackground(calendarID)
                if fields.calendarID != calendarID { refreshCalendarInBackground(fields.calendarID) }
            } else {
                windows[calendarID] = nil
                if fields.calendarID != calendarID { windows[fields.calendarID] = nil }
                rawByCalendar[calendarID] = nil; syncTokens[calendarID] = nil
            }
        }
        do {
            return try executeSaveSeriesHTTP(fields, occurrence: occurrence, scope: scope, tells: tells).event
        } catch HTTPError.rateLimited, HTTPError.serverUnavailable {
            throw CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.")
        } catch HTTPError.gone {
            throw CalendarFailure.conflict("El evento ya no existe en Google.")
        }
    }

    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws {
        guard scope != .this else { return try delete(occurrence) }
        defer {
            seriesRules[occurrence.seriesID] = nil
            if loadsInBackground { refreshCalendarInBackground(occurrence.calendarID) }
            else { windows[occurrence.calendarID] = nil; rawByCalendar[occurrence.calendarID] = nil; syncTokens[occurrence.calendarID] = nil }
        }
        do {
            try executeDeleteSeriesHTTP(occurrence, scope: scope)
        } catch HTTPError.rateLimited, HTTPError.serverUnavailable {
            throw CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.")
        } catch HTTPError.gone {
            throw CalendarFailure.conflict("El evento ya no existe en Google.")
        }
    }

    func existing(_ path: String) throws -> [String: Any] {
        let json = try get(path, [:])
        guard json["status"] as? String != "cancelled" else { throw CalendarFailure.conflict("El evento se borró en Google; no se ha vuelto a crear.") }
        return json
    }

    func delete(_ value: CalendarEvent) throws {
        let tag = etags[value.eventID] ?? stateLock.withLock { sharedEtags[value.eventID] }
        _ = try write("DELETE", "/calendars/\(escape(value.calendarID))/events/\(escape(value.eventID))", nil, etag: tag, query: Self.untold)
        windows[value.calendarID]?.events.removeAll { $0.eventID == value.eventID }
        rawByCalendar[value.calendarID]?[value.eventID] = nil
        etags[value.eventID] = nil
    }

    func store(_ event: CalendarEvent, etag: String?) {
        etags[event.eventID] = etag
        guard windows[event.calendarID] != nil, deleting[event.eventID] == nil else { return }
        windows[event.calendarID]!.events.removeAll { $0.eventID == event.eventID }
        windows[event.calendarID]!.events.append(event)
    }

    // MARK: - HTTP Wire Layer

    /// Not allowed, and it will not be later either: any reason but having asked too much.
    static func refused(_ error: [String: Any]) -> Bool {
        let reasons = (error["errors"] as? [[String: Any]] ?? []).compactMap { $0["reason"] as? String }
        return !reasons.isEmpty && !reasons.contains { $0.lowercased().contains("limit") || $0.lowercased().contains("quota") }
    }
    func get(_ path: String, _ query: [String: String?]) throws -> [String: Any] { try write("GET", path, nil, etag: nil, query: query) }

    private func getRaw(_ path: String, _ query: [String: String?]) throws -> [String: Any] {
        try writeRaw("GET", path, nil, etag: nil, query: query)
    }

    func write(_ method: String, _ path: String, _ body: [String: Any]?, etag: String?, query: [String: String?] = [:]) throws -> [String: Any] {
        do {
            return try writeRaw(method, path, body, etag: etag, query: query)
        } catch HTTPError.gone {
            throw CalendarFailure.conflict("El evento ya no existe en Google.")
        } catch HTTPError.rateLimited, HTTPError.serverUnavailable {
            throw CalendarFailure.unavailable("Google no está disponible ahora; queda pendiente.")
        }
    }

    private func writeRaw(_ method: String, _ path: String, _ body: [String: Any]?, etag: String?, query: [String: String?] = [:]) throws -> [String: Any] {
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
        case 403 where method != "GET" && Self.refused(response.json["error"] as? [String: Any] ?? [:]): throw CalendarFailure.invalid("Google no te deja cambiar este evento.")
        case 410: throw HTTPError.gone
        case 404 where method == "DELETE": throw HTTPError.gone
        case 404: throw CalendarFailure.conflict("El evento ya no existe en Google.")
        case 429: throw HTTPError.rateLimited(retryAfter: response.retryAfter)
        case 500...599, 403: throw HTTPError.serverUnavailable(retryAfter: response.retryAfter)
        default: throw CalendarFailure.invalid("Google rechazó el cambio (\(response.status)).")
        }
    }

    func escape(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~@"))) ?? text }

    // MARK: - JSON → Model Decoding

    private func rawRecord(_ item: [String: Any], calendarID: String) -> GoogleRawRecord? {
        guard let event = snapshot(item, calendarID: calendarID) else { return nil }
        let startTZ = (item["start"] as? [String: Any])?["timeZone"] as? String
        return GoogleRawRecord(event: event, etag: item["etag"] as? String, timeZone: startTZ)
    }

    func snapshot(_ item: [String: Any], calendarID: String) -> CalendarEvent? {
        guard let id = item["id"] as? String else { return nil }
        let start = item["start"] as? [String: Any] ?? [:], end = item["end"] as? [String: Any] ?? [:]
        guard let startDate = date(start), let endDate = date(end) else {
            guard item["status"] as? String == "cancelled" else { return nil }
            var value = CalendarEvent(eventID: id, calendarID: calendarID, title: "", start: "", end: "")
            value.cancelled = true
            value.seriesID = item["recurringEventId"] as? String ?? id
            value.originalStart = ((item["originalStartTime"] as? [String: Any]).flatMap(date)).map(CalendarDates.text) ?? ""
            value.allDay = (item["originalStartTime"] as? [String: Any])?["date"] != nil
            return value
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
        // One that said no is not booked.
        value.hasRoom = attendees.contains { $0["resource"] as? Bool == true && $0["responseStatus"] as? String != "declined" }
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
        return GoogleDateFormat.parseDay(text)
    }
}
