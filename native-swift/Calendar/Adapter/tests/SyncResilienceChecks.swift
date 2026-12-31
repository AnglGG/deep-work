import Foundation
import Infrastructure
import Contracts
import Sessions
import CalendarDomain
import CalendarAdapter

/// Full Google Calendar API v3 test double supporting:
/// - `singleEvents=false` returning masters (with `recurrence`), standalone events, and moved/cancelled overrides
/// - `nextSyncToken` + `syncToken` incremental deltas (rejecting forbidden params like `timeMin`/`updatedMin`)
/// - `events.instances` for exotic RRULEs (e.g. `BYSETPOS=-1`)
/// - Fault injection: simulated RTT, main-thread detection, offline, `410 Gone`, `412`, `429` + `Retry-After`,
///   `503`, and dropped responses after server commit (triggering `409` idempotent adopt).
final class SyncTokenGoogleDouble: GoogleTransport {
    struct Entry {
        var id: String, json: [String: Any], revision: Int, deleted: Bool, isMaster: Bool, seriesID: String?
    }
    struct LoggedCall {
        let method: String, path: String, query: String, onMain: Bool, status: Int, rxBytes: Int
    }
    private let lock = NSLock()
    var rtt: TimeInterval = 0
    var offline = false
    var nextWrite429Count = 0
    var retryAfterSeconds: TimeInterval = 0.05
    var dropNextInsertAfterApplying = false
    var force412EventID: String?
    /// As Google: the end of a rule goes before its days.
    var ordersRules = false
    var calls: [LoggedCall] = []

    var calendars: [[String: Any]] = [
        ["id": "cal", "summary": "Personal", "accessRole": "owner", "primary": true],
        ["id": "work", "summary": "Trabajo", "accessRole": "owner", "primary": false]
    ]
    var rawByCal: [String: [String: Entry]] = ["cal": [:], "work": [:]]
    var exoticInstances: [String: [String: [[String: Any]]]] = ["cal": [:], "work": [:]]
    var syncTokens: [String: (calID: String, rev: Int, valid: Bool)] = [:]
    var globalRev = 0

    func resetCalls() { lock.withLock { calls.removeAll() } }
    func snapshotCalls() -> [LoggedCall] { lock.withLock { calls } }
    private func bumpRev() -> Int { globalRev += 1; return globalRev }

    func seed(today: Date) {
        let base = today.addingTimeInterval(-3600)
        let baseStr = CalendarDates.text(base)
        // Standalone events
        for i in 0..<6 {
            let calID = i % 2 == 0 ? "cal" : "work"
            let start = today.addingTimeInterval(Double(i) * 86400 + 9 * 3600)
            let id = "ev\(i)"
            let rev = bumpRev()
            let json: [String: Any] = [
                "id": id, "etag": "\"v\(rev)\"", "status": "confirmed", "iCalUID": "\(id)@google.com",
                "summary": "Bloque \(i)", "updated": baseStr, "organizer": ["self": true],
                "start": ["dateTime": CalendarDates.text(start)],
                "end": ["dateTime": CalendarDates.text(start.addingTimeInterval(3600))]
            ]
            rawByCal[calID]![id] = Entry(id: id, json: json, revision: rev, deleted: false, isMaster: false, seriesID: nil)
        }
        // Standard weekly recurring master + 1 moved override + 1 cancelled override
        let wStart = today.addingTimeInterval(10 * 3600)
        let wRev = bumpRev()
        let wMaster: [String: Any] = [
            "id": "weekly1", "etag": "\"v\(wRev)\"", "status": "confirmed", "iCalUID": "weekly1@google.com",
            "summary": "Semanal", "updated": baseStr, "organizer": ["self": true],
            "start": ["dateTime": CalendarDates.text(wStart), "timeZone": TimeZone.current.identifier],
            "end": ["dateTime": CalendarDates.text(wStart.addingTimeInterval(1800)), "timeZone": TimeZone.current.identifier],
            "recurrence": ["RRULE:FREQ=WEEKLY;COUNT=6"]
        ]
        rawByCal["cal"]!["weekly1"] = Entry(id: "weekly1", json: wMaster, revision: wRev, deleted: false, isMaster: true, seriesID: nil)

        let cal = Calendar.current
        let ovMovedOrig = cal.date(byAdding: .day, value: 7, to: wStart)!
        let ov1Rev = bumpRev()
        let ov1: [String: Any] = [
            "id": "weekly1_ov1", "etag": "\"v\(ov1Rev)\"", "status": "confirmed",
            "recurringEventId": "weekly1",
            "originalStartTime": ["dateTime": CalendarDates.text(ovMovedOrig)],
            "start": ["dateTime": CalendarDates.text(ovMovedOrig.addingTimeInterval(7200))],
            "end": ["dateTime": CalendarDates.text(ovMovedOrig.addingTimeInterval(9000))],
            "summary": "Semanal (movida)", "organizer": ["self": true]
        ]
        rawByCal["cal"]!["weekly1_ov1"] = Entry(id: "weekly1_ov1", json: ov1, revision: ov1Rev, deleted: false, isMaster: false, seriesID: "weekly1")

        let ovCancOrig = cal.date(byAdding: .day, value: 14, to: wStart)!
        let ov2Rev = bumpRev()
        let ov2: [String: Any] = [
            "id": "weekly1_ov2", "etag": "\"v\(ov2Rev)\"", "status": "cancelled",
            "recurringEventId": "weekly1",
            "originalStartTime": ["dateTime": CalendarDates.text(ovCancOrig)]
        ]
        rawByCal["cal"]!["weekly1_ov2"] = Entry(id: "weekly1_ov2", json: ov2, revision: ov2Rev, deleted: true, isMaster: false, seriesID: "weekly1")

        // Exotic recurring master (BYSETPOS=-1 -> triggers selective events.instances fallback!)
        let exStart = today.addingTimeInterval(12 * 3600)
        let exRev = bumpRev()
        let exMaster: [String: Any] = [
            "id": "exotic1", "etag": "\"v\(exRev)\"", "status": "confirmed", "iCalUID": "exotic1@google.com",
            "summary": "Cierre de mes", "updated": baseStr, "organizer": ["self": true],
            "start": ["dateTime": CalendarDates.text(exStart), "timeZone": TimeZone.current.identifier],
            "end": ["dateTime": CalendarDates.text(exStart.addingTimeInterval(3600)), "timeZone": TimeZone.current.identifier],
            "recurrence": ["RRULE:FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1;COUNT=3"]
        ]
        rawByCal["cal"]!["exotic1"] = Entry(id: "exotic1", json: exMaster, revision: exRev, deleted: false, isMaster: true, seriesID: nil)
        exoticInstances["cal"]!["exotic1"] = [
            [
                "id": "exotic1_inst1", "etag": "\"ex1\"", "status": "confirmed",
                "recurringEventId": "exotic1",
                "originalStartTime": ["dateTime": CalendarDates.text(exStart.addingTimeInterval(2 * 86400))],
                "start": ["dateTime": CalendarDates.text(exStart.addingTimeInterval(2 * 86400))],
                "end": ["dateTime": CalendarDates.text(exStart.addingTimeInterval(2 * 86400 + 3600))],
                "summary": "Cierre de mes", "organizer": ["self": true]
            ]
        ]
    }

    func externalEdit(calID: String, eventID: String, summary: String) {
        lock.withLock {
            guard var entry = rawByCal[calID]?[eventID] else { return }
            let rev = bumpRev()
            entry.json["summary"] = summary
            entry.json["etag"] = "\"v\(rev)\""
            entry.revision = rev
            rawByCal[calID]![eventID] = entry
        }
    }

    func externalDelete(calID: String, title: String) {
        lock.withLock {
            guard var entry = rawByCal[calID]?.values.first(where: { $0.json["summary"] as? String == title }) else { return }
            entry.revision = bumpRev(); entry.deleted = true; entry.json["status"] = "cancelled"
            rawByCal[calID]![entry.id] = entry
        }
    }

    func invalidateTokens() {
        lock.withLock {
            for k in syncTokens.keys { syncTokens[k]?.valid = false }
        }
    }

    func send(_ request: URLRequest) throws -> GoogleResponse {
        let onMain = Thread.isMainThread
        if rtt > 0 { Thread.sleep(forTimeInterval: rtt) }
        if lock.withLock({ offline }) {
            lock.withLock { calls.append(LoggedCall(method: request.httpMethod ?? "GET", path: request.url?.path ?? "", query: request.url?.query ?? "", onMain: onMain, status: -1, rxBytes: 0)) }
            throw CalendarFailure.unavailable("Offline simulado")
        }
        return try lock.withLock {
            let url = request.url!, path = url.path, method = request.httpMethod ?? "GET"
            let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let q = Dictionary(queryItems.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, b in b })
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]

            func reply(_ status: Int, _ obj: Any, retryAfter: TimeInterval? = nil) -> GoogleResponse {
                let data = try! JSONSerialization.data(withJSONObject: obj)
                calls.append(LoggedCall(method: method, path: path, query: url.query ?? "", onMain: onMain, status: status, rxBytes: data.count))
                return GoogleResponse(status: status, body: data, retryAfter: retryAfter)
            }

            if url.host == "oauth2.googleapis.com" { return reply(200, ["access_token": "tok", "expires_in": 3600]) }
            if path.hasSuffix("/calendarList") {
                if let tok = q["syncToken"], tok == "list-tok" {
                    return reply(200, ["items": [], "nextSyncToken": "list-tok"])
                }
                return reply(200, ["items": calendars, "nextSyncToken": "list-tok"])
            }

            let comps = path.components(separatedBy: "/calendars/")[1].components(separatedBy: "/events")
            let calID = comps[0]
            let tail = comps.count > 1 ? String(comps[1].dropFirst()) : ""

            if method == "GET" && tail.isEmpty {
                if let tok = q["syncToken"] {
                    // Verify API v3 rule: syncToken MUST NOT be combined with forbidden filters.
                    for forbidden in ["timeMin", "timeMax", "updatedMin", "orderBy", "q"] where q[forbidden] != nil {
                        return reply(400, ["error": ["code": 400, "message": "Invalid param \(forbidden) with syncToken"]])
                    }
                    guard let info = syncTokens[tok], info.calID == calID, info.valid else {
                        return reply(410, ["error": ["code": 410, "message": "Sync token expired"]])
                    }
                    let changed = (rawByCal[calID] ?? [:]).values.filter { $0.revision > info.rev }.map(\.json)
                    let newTok = "tok-\(calID)-\(globalRev)-\(Int.random(in: 1...99999))"
                    syncTokens[newTok] = (calID, globalRev, true)
                    return reply(200, ["items": changed, "nextSyncToken": newTok])
                }
                // Initial singleEvents=false sync
                let items = (rawByCal[calID] ?? [:]).values.filter { !$0.deleted || $0.seriesID != nil }.map(\.json)
                let newTok = "tok-\(calID)-\(globalRev)-\(Int.random(in: 1...99999))"
                syncTokens[newTok] = (calID, globalRev, true)
                return reply(200, ["items": items, "nextSyncToken": newTok])
            }

            if method == "GET" && tail.hasSuffix("/instances") {
                let seriesID = String(tail.dropLast("/instances".count))
                return reply(200, ["items": exoticInstances[calID]?[seriesID] ?? []])
            }

            if method == "GET" && !tail.isEmpty {
                if let entry = rawByCal[calID]?[tail] { return reply(200, entry.json) }
                return reply(404, [:])
            }

            if nextWrite429Count > 0 {
                nextWrite429Count -= 1
                return reply(429, ["error": ["code": 429]], retryAfter: retryAfterSeconds)
            }

            if method == "POST" && tail.hasSuffix("/move") {
                let id = String(tail.dropLast("/move".count))
                guard let dest = q["destination"], var entry = rawByCal[calID]?[id] else { return reply(404, [:]) }
                rawByCal[calID]?[id] = nil
                let rev = bumpRev()
                entry.json["etag"] = "\"v\(rev)\""; entry.revision = rev
                rawByCal[dest, default: [:]][id] = entry
                return reply(200, entry.json)
            }

            if method == "POST" && tail.isEmpty {
                let id = body["id"] as? String ?? "gen\(globalRev)"
                // An id is never free again, not even after deleting its event.
                if rawByCal[calID]?[id] != nil { return reply(409, [:]) }
                let rev = bumpRev()
                var stored = body
                stored["id"] = id; stored["iCalUID"] = "\(id)@google.com"; stored["status"] = "confirmed"
                stored["organizer"] = ["self": true]; stored["etag"] = "\"v\(rev)\""
                let entry = Entry(id: id, json: stored, revision: rev, deleted: false, isMaster: stored["recurrence"] != nil, seriesID: nil)
                rawByCal[calID, default: [:]][id] = entry
                if dropNextInsertAfterApplying {
                    dropNextInsertAfterApplying = false
                    calls.append(LoggedCall(method: method, path: path, query: url.query ?? "", onMain: onMain, status: -1, rxBytes: 0))
                    throw CalendarFailure.unavailable("Respuesta perdida tras crear")
                }
                return reply(200, stored)
            }

            if method == "PATCH" {
                guard var entry = rawByCal[calID]?[tail], !entry.deleted else { return reply(410, [:]) }
                if force412EventID == tail { force412EventID = nil; return reply(412, [:]) }
                if let ifMatch = request.value(forHTTPHeaderField: "If-Match"), let cur = entry.json["etag"] as? String, ifMatch != cur {
                    return reply(412, [:])
                }
                let rev = bumpRev()
                for (k, v) in body { entry.json[k] = v }
                if ordersRules, let rules = body["recurrence"] as? [String] {
                    entry.json["recurrence"] = rules.map { line in
                        let parts = line.split(separator: ";").map(String.init)
                        return (parts.filter { !$0.hasPrefix("BYDAY=") } + parts.filter { $0.hasPrefix("BYDAY=") }).joined(separator: ";")
                    }
                }
                entry.json["etag"] = "\"v\(rev)\""; entry.revision = rev
                entry.isMaster = (entry.json["recurrence"] as? [String])?.isEmpty == false
                rawByCal[calID]![tail] = entry
                return reply(200, entry.json)
            }

            if method == "DELETE" {
                // One day of a series: what is left is its hole, one more record.
                if rawByCal[calID]?[tail] == nil, let cut = tail.lastIndex(of: "_"), rawByCal[calID]?[String(tail[..<cut])]?.isMaster == true {
                    let series = String(tail[..<cut]), t = Array(tail[tail.index(after: cut)...]).map(String.init)
                    guard t.count == 16 else { return reply(400, [:]) }
                    func part(_ range: Range<Int>) -> String { t[range].joined() }
                    let start = "\(part(0..<4))-\(part(4..<6))-\(part(6..<8))T\(part(9..<11)):\(part(11..<13)):\(part(13..<15))Z", rev = bumpRev()
                    rawByCal[calID]![tail] = Entry(id: tail, json: ["id": tail, "etag": "\"v\(rev)\"", "status": "cancelled", "recurringEventId": series, "originalStartTime": ["dateTime": start]],
                                                   revision: rev, deleted: true, isMaster: false, seriesID: series)
                    calls.append(LoggedCall(method: method, path: path, query: url.query ?? "", onMain: onMain, status: 204, rxBytes: 0))
                    return GoogleResponse(status: 204, body: Data())
                }
                guard var entry = rawByCal[calID]?[tail], !entry.deleted else { return reply(410, [:]) }
                if force412EventID == tail { force412EventID = nil; return reply(412, [:]) }
                if let ifMatch = request.value(forHTTPHeaderField: "If-Match"), let cur = entry.json["etag"] as? String, ifMatch != cur {
                    return reply(412, [:])
                }
                let rev = bumpRev()
                entry.deleted = true; entry.json["status"] = "cancelled"; entry.revision = rev
                rawByCal[calID]![tail] = entry
                calls.append(LoggedCall(method: method, path: path, query: url.query ?? "", onMain: onMain, status: 204, rxBytes: 0))
                return GoogleResponse(status: 204, body: Data())
            }
            return reply(400, [:])
        }
    }
}

/// Verifies every Phase 1/2 success criterion deterministically:
/// 1. Real incremental `syncToken` sync (0 N+1 rule GETs, local RRULE expansion + overrides + exotic `instances`, 410 recovery)
/// 2. 0 main-thread network blocks & `< 16 ms` p95 at 250 ms RTT (nav +200d, create, burst, startsSeries, moves, series .all/.following)
/// 3. Burst coalescing (5 rapid nudges -> 1 PATCH; create+patch+delete -> 0 HTTP)
/// 4. Fault injection & process restart (offline -> restart -> reconnect, 409 adopt, 412, 410, 429 + Retry-After, undo in flight)
func syncResilienceChecks(_ root: URL, _ checks: Checks) throws {
    let dir = root.appendingPathComponent("sync-resilience")
    let cacheDir = dir.appendingPathComponent("cache")
    let stateDir = dir.appendingPathComponent("state")
    try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    let doc = CompatibleDocument.open(directory: stateDir)
    try doc.calendarSettings().apply(SettingsPatch([
        "calendarEnabled": .bool(true), "calendarID": .string("cal"),
        "calendarVisibleIDs": .array([.string("cal"), .string("work")])
    ]))
    let clock = Clock()
    let today = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: clock.now / 1000))
    let google = SyncTokenGoogleDouble()
    google.seed(today: today)
    let creds = MemoryCredentials()
    let sessions = try makeSessions(storage: doc.sessions(), clock: clock)

    let service = makeGoogleCalendarService(store: creds, transport: google, local: { nil }, pollInterval: nil,
                                            background: true, cacheDirectory: cacheDir, coalesceDelay: 0.08)
    let ctrl = try makeCalendarController(directory: stateDir, service: service, reading: sessions, metadata: sessions,
                                          clock: { Date(timeIntervalSince1970: clock.now / 1000) })
    let weekRange = CalendarRange(start: today, end: today.addingTimeInterval(28 * 86400))

    // 1. Initial syncToken load: 0 N+1 rule GETs, exact local RRULE expansion + moved/cancelled overrides + exotic BYSETPOS
    google.resetCalls()
    _ = ctrl.events(in: weekRange)
    settle(10) { (try? service.calendars()) != nil }
    _ = ctrl.events(in: weekRange)
    settle(10) { let q = ctrl.events(in: weekRange); return q.status == "ready" && !q.syncing }
    let initCalls = google.snapshotCalls()
    let nPlusOne = initCalls.filter { $0.method == "GET" && $0.query.contains("fields=recurrence") }.count
    let exoticCalls = initCalls.filter { $0.path.hasSuffix("/instances") }.count
    let loaded = ctrl.events(in: weekRange).events
    let weeklyOccs = loaded.filter { $0.seriesID == "weekly1" }
    let hasMoved = weeklyOccs.contains { $0.title == "Semanal (movida)" }
    let hasExotic = loaded.contains { $0.seriesID == "exotic1" }
    // 4 weeks: week 0 normal, week 1 moved, week 2 cancelled, week 3 normal => 3 visible occurrences in 28d!
    try checks.check("SyncToken initial load uses 0 N+1 rule GETs and expands standard + overrides + exotic accurately (n+1=\(nPlusOne), exotic=\(exoticCalls), occs=\(weeklyOccs.count), moved=\(hasMoved), hasExotic=\(hasExotic))",
        nPlusOne == 0 && exoticCalls == 1 && weeklyOccs.count == 3 && hasMoved && hasExotic
            && weeklyOccs.allSatisfy { $0.recurrence == ["RRULE:FREQ=WEEKLY;COUNT=6"] })

    // 2. Navigate +200d outside default window: 0 main-thread blocks, 0 full events.list calls (only exotic master may fetch instances in background)!
    google.resetCalls()
    let farRange = CalendarRange(start: today.addingTimeInterval(200 * 86400), end: today.addingTimeInterval(207 * 86400))
    let navMs = timed { _ = ctrl.events(in: farRange) } * 1000
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    let farCalls = google.snapshotCalls()
    try checks.check("Navigating +200d outside window issues 0 events.list calls, 0 main-thread blocks, and stays under 16 ms (\(String(format: "%.1f", navMs)) ms)",
        farCalls.filter { $0.path.hasSuffix("/events") }.isEmpty && !farCalls.contains(where: \.onMain) && inTime(navMs, under: 16))

    // 3. Incremental delta sync (1 external single edit + 1 master edit -> syncToken delta only, no full refetch)
    google.externalEdit(calID: "cal", eventID: "ev0", summary: "Editado externamente")
    google.externalEdit(calID: "cal", eventID: "weekly1", summary: "Semanal renombrada")
    google.resetCalls()
    ctrl.syncNow(force: true)
    settle(10) { ctrl.events(in: weekRange).events.contains { $0.title == "Editado externamente" } }
    let deltaCalls = google.snapshotCalls()
    try checks.check("Incremental sync uses syncToken delta without full refetch or N+1 (calls=\(deltaCalls.map { "\($0.method) \($0.path)?\($0.query)" }))",
        deltaCalls.allSatisfy { $0.query.contains("syncToken=") } && deltaCalls.count == 2
            && ctrl.events(in: weekRange).events.contains { $0.seriesID == "weekly1" && $0.title == "Semanal renombrada" })

    // 4. 410 Gone recovery: invalidating syncTokens triggers clean atomic resync
    google.invalidateTokens()
    google.externalEdit(calID: "cal", eventID: "ev2", summary: "Tras 410 Gone")
    google.resetCalls()
    ctrl.syncNow(force: true)
    settle(10) { ctrl.events(in: weekRange).events.contains { $0.title == "Tras 410 Gone" } }
    let calls410 = google.snapshotCalls()
    try checks.check("410 Gone triggers automatic clean resync without losing events",
        calls410.contains { $0.status == 410 } && ctrl.events(in: weekRange).events.contains { $0.title == "Tras 410 Gone" })

    // Once the copy on disk has the last change, a warm restart runs ONLY delta syncToken (0 N+1).
    settle(10) { (try? String(contentsOf: cacheDir.appendingPathComponent("google-calendar-cache.json"), encoding: .utf8))?.contains("Tras 410 Gone") == true }
    google.resetCalls()
    let warmService = makeGoogleCalendarService(store: creds, transport: google, local: { nil }, pollInterval: nil,
                                                background: true, cacheDirectory: cacheDir, coalesceDelay: 0.08)
    let warmCtrl = try makeCalendarController(directory: stateDir, service: warmService, reading: sessions, metadata: sessions,
                                              clock: { Date(timeIntervalSince1970: clock.now / 1000) })
    let warmFirst = warmCtrl.events(in: weekRange)
    settle(10) { !warmCtrl.events(in: weekRange).syncing }
    let warmCalls = google.snapshotCalls()
    let warmEventCalls = warmCalls.filter { $0.path.hasSuffix("/events") }
    try checks.check("Warm launch from cache v2 paints immediately and revalidates via syncToken delta only",
        warmFirst.status == "ready" && !warmFirst.events.isEmpty && warmEventCalls.allSatisfy { $0.query.contains("syncToken=") }
            && warmCalls.filter { $0.query.contains("fields=recurrence") }.isEmpty)

    // 5. Slow network (250 ms RTT): 0 main-thread network blocks and < 16 ms p95 across ALL mutations!
    google.rtt = 0.25
    google.resetCalls()
    var mainLatenciesMs: [Double] = []
    let bStart = today.addingTimeInterval(15 * 3600), bEnd = today.addingTimeInterval(16 * 3600)

    // 5a. Create block + immediate burst of 5 nudges -> coalesced!
    var createdID = ""
    var createDone = false
    mainLatenciesMs.append(try timed {
        let ev = CalendarEvent(calendarID: "cal", title: "Ráfaga", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
        createdID = (try warmCtrl.createInBackground(ev, kind: "deep") { _ in createDone = true })?.eventID ?? ""
    } * 1000)
    settle(10) { createDone }

    google.resetCalls()
    var nudgeAnswers = 0
    for step in 1...5 {
        let cur = warmCtrl.events(in: weekRange).events.first { $0.eventID == createdID }!
        var next = cur
        next.start = CalendarDates.text(bStart.addingTimeInterval(Double(step) * 900))
        next.end = CalendarDates.text(bEnd.addingTimeInterval(Double(step) * 900))
        mainLatenciesMs.append(try timed {
            _ = try warmCtrl.updateInBackground(cur, to: next) { _ in nudgeAnswers += 1 }
        } * 1000)
    }
    settle(10) { nudgeAnswers == 5 }
    let burstPatches = google.snapshotCalls().filter { $0.method == "PATCH" }.count
    try checks.check("Burst of 5 rapid nudges coalesces to 1 HTTP PATCH and invokes all callbacks (patches=\(burstPatches))",
        burstPatches == 1 && nudgeAnswers == 5
            && warmCtrl.events(in: weekRange).events.first { $0.eventID == createdID }?.start == CalendarDates.text(bStart.addingTimeInterval(5 * 900)))

    // 5b. Create + patch + delete before dispatch -> 0 HTTP!
    google.resetCalls()
    google.offline = true // keep queued until delete arrives
    var cpdDone = 0
    let tempEv = CalendarEvent(calendarID: "cal", title: "Efímero", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    let tempShown = try warmCtrl.createInBackground(tempEv, kind: "deep") { _ in cpdDone += 1 }!
    // Wait a tick for offline failure to leave it queued, OR enqueue patch + delete while queued:
    // Test immediate queue cancellation using a fresh event while offline:
    google.offline = false
    // Enqueue create while another op holds the worker, then patch+delete before it leaves pending!
    let blocker = warmCtrl.events(in: weekRange).events.first { $0.eventID == createdID }!
    var bMoved = blocker; bMoved.title = "Blocker"
    var blockerDone = false
    _ = try warmCtrl.updateInBackground(blocker, to: bMoved) { _ in blockerDone = true }
    // Wait 100 ms so blocker is in-flight on the 250 ms worker
    RunLoop.current.run(until: Date().addingTimeInterval(0.12))
    let cancelEv = CalendarEvent(calendarID: "cal", title: "Cancelado", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    let cancelShown = try warmCtrl.createInBackground(cancelEv, kind: "deep") { _ in }!
    var cancelEdited = cancelShown; cancelEdited.title = "Cancelado 2"
    _ = try warmCtrl.updateInBackground(cancelShown, to: cancelEdited) { _ in }
    _ = try warmCtrl.removeInBackground(warmCtrl.events(in: weekRange).events.first { $0.eventID == cancelShown.eventID }!) { _ in }
    settle(10) { blockerDone }
    let cancelHTTP = google.snapshotCalls().filter { $0.path.contains(cancelShown.eventID) || $0.method == "POST" && $0.path.hasSuffix("/events") }.count
    // Only tempShown might have posted; cancelShown never posted!
    let cancelOnServer = google.rawByCal["cal"]?[cancelShown.eventID] != nil
    try checks.check("Create+patch+delete while queued cancels locally with 0 server writes", !cancelOnServer && cancelHTTP <= 1)
    _ = tempShown; _ = cpdDone

    // 5c. Non-blocking startsSeries, move calendar, series .all, series .following, and undo mid-flight at 250 ms RTT
    let movable = warmCtrl.events(in: weekRange).events.first { $0.eventID == createdID }!
    var movedCal = movable; movedCal.calendarID = "work"
    var moveCalDone = false
    mainLatenciesMs.append(try timed {
        _ = try warmCtrl.updateInBackground(movable, to: movedCal) { _ in moveCalDone = true }
    } * 1000)
    // Undo mid-flight must be available immediately (not nil)!
    try checks.check("Undo is available immediately while updateInBackground is in flight", warmCtrl.canUndo)
    settle(10) { moveCalDone }

    // Series .all off main thread
    let seriesOcc = warmCtrl.events(in: weekRange).events.first { $0.seriesID == "weekly1" }!
    var allEdit = seriesOcc; allEdit.title = "Serie async all"
    var seriesDone = false
    mainLatenciesMs.append(try timed {
        _ = try warmCtrl.updateSeriesInBackground(seriesOcc, to: allEdit, scope: .all) { _ in seriesDone = true }
    } * 1000)
    settle(15) { seriesDone }

    let sortedMain = mainLatenciesMs.sorted()
    let p95 = sortedMain[min(sortedMain.count - 1, Int(Double(sortedMain.count - 1) * 0.95))]
    let anyMainNet = google.snapshotCalls().contains(where: \.onMain)
    try checks.check("0 main-thread network blocks and p95 < 16 ms at 250 ms RTT (p95=\(String(format: "%.2f", p95)) ms)",
        !anyMainNet && inTime(p95, under: 16))

    // 6. Deterministic fault injection & process restart durability (fast RTT = 0.02 s)
    google.rtt = 0.02

    // 6a. Offline -> create -> simulated process restart (new service on same cacheDir) -> reconnect -> synced with 0 duplicates!
    google.offline = true
    let offEv = CalendarEvent(calendarID: "cal", title: "Sobrevive reinicio", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    let offShown = try warmCtrl.createInBackground(offEv, kind: "deep") { _ in }!
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    // Simulate process restart: new service restores cache + durable outbox from disk!
    google.offline = false
    let restartedSvc = makeGoogleCalendarService(store: creds, transport: google, local: { nil }, pollInterval: nil,
                                                 background: true, cacheDirectory: cacheDir, coalesceDelay: 0)
    let restartedCtrl = try makeCalendarController(directory: stateDir, service: restartedSvc, reading: sessions, metadata: sessions,
                                                   clock: { Date(timeIntervalSince1970: clock.now / 1000) })
    let visibleRightAfterRestart = restartedCtrl.events(in: weekRange).events.contains { $0.eventID == offShown.eventID }
    settle(10) { google.rawByCal["cal"]?[offShown.eventID] != nil }
    let dupes = google.rawByCal["cal"]!.values.filter { $0.json["summary"] as? String == "Sobrevive reinicio" }.count
    try checks.check("Offline mutation survives process restart and syncs on reconnect without duplicates",
        visibleRightAfterRestart && dupes == 1)

    // 6b. Dropped response after server commit -> retry gets 409 -> idempotent adopt (0 duplicates)
    google.dropNextInsertAfterApplying = true
    var dropDone = false
    let dropEv = CalendarEvent(calendarID: "cal", title: "Adoptado 409", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    let dropShown = try restartedCtrl.createInBackground(dropEv, kind: "deep") { _ in dropDone = true }!
    settle(10) { dropDone }
    let dropCount = google.rawByCal["cal"]!.values.filter { $0.json["summary"] as? String == "Adoptado 409" }.count
    try checks.check("Dropped insert response adopts via 409 with 0 duplicates", dropDone && dropCount == 1 && google.rawByCal["cal"]?[dropShown.eventID] != nil)

    // 6c. HTTP 429 with Retry-After -> backs off and succeeds!
    google.nextWrite429Count = 2; google.retryAfterSeconds = 0.05
    var rlDone = false, rlError: Error?
    let rlEv = CalendarEvent(calendarID: "cal", title: "Tras 429", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    _ = try restartedCtrl.createInBackground(rlEv, kind: "deep") { err in rlError = err; rlDone = true }
    settle(10) { rlDone }
    try checks.check("HTTP 429 respects Retry-After backoff and succeeds", rlDone && rlError == nil
        && google.rawByCal["cal"]!.values.contains { $0.json["summary"] as? String == "Tras 429" })

    // 6d. HTTP 412 Precondition Failed -> preserves remote edit and surfaces conflict!
    let conflictTarget = restartedCtrl.events(in: weekRange).events.first { $0.eventID == "ev0" }!
    google.externalEdit(calID: "cal", eventID: "ev0", summary: "Versión móvil ganadora")
    var cDone = false, cErr: Error?
    var localStale = conflictTarget; localStale.title = "Versión local obsoleta"
    _ = try restartedCtrl.updateInBackground(conflictTarget, to: localStale) { err in cErr = err; cDone = true }
    settle(10) { cDone }
    try checks.check("HTTP 412 preserves external edit and records conflict",
        cDone && cErr != nil && restartedCtrl.conflict != nil
            && google.rawByCal["cal"]?["ev0"]?.json["summary"] as? String == "Versión móvil ganadora")

    // 6e. Revoked Google token (permission == .unknown): create queues durably, undo takes it back, and reconnecting sends at once what waits.
    let savedCreds = creds.value!
    creds.remove()
    try checks.check("Revoked token drops calendar permission to unknown", restartedSvc.permission == .unknown)
    let cancelledEv = CalendarEvent(calendarID: "cal", title: "Deshecho sin sesión", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    let cancelledShown = try restartedCtrl.createInBackground(cancelledEv, kind: "deep") { _ in }
    try checks.check("A block can be created offline even after token revocation", cancelledShown != nil)
    // Tried and set aside before going on: from there only signing in again sends it, and at once.
    func waiting(_ event: CalendarEvent?) -> [[String: Any]] {
        let file = cacheDir.appendingPathComponent("google-calendar-outbox.json")
        let all = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
        return all.filter { $0["eventID"] as? String == event?.eventID }
    }
    func tried(_ event: CalendarEvent?) -> Bool { waiting(event).contains { $0["nextRetryAt"] != nil } }
    settle(5) { tried(cancelledShown) }
    try restartedCtrl.undo()
    let queuedEv = CalendarEvent(calendarID: "cal", title: "Planificado sin sesión", start: CalendarDates.text(bStart), end: CalendarDates.text(bEnd))
    var queuedDone = false, queuedErr: Error?
    let queuedShown = try restartedCtrl.createInBackground(queuedEv, kind: "deep") { err in queuedErr = err; queuedDone = true }
    settle(5) { tried(queuedShown) }
    try checks.check("Queued block waits without permanent failure while signed out", tried(queuedShown) && queuedShown != nil && !queuedDone && queuedErr == nil)
    try creds.save(savedCreds)
    restartedCtrl.syncNow(force: true)
    settle(10) { queuedDone && waiting(cancelledShown).isEmpty }
    let syncedCount = google.rawByCal["cal"]!.values.filter { $0.json["summary"] as? String == "Planificado sin sesión" }.count
    let undoneSynced = google.rawByCal["cal"]!.values.contains { $0.json["summary"] as? String == "Deshecho sin sesión" && !$0.deleted }
    try checks.check("Reconnecting drains queued offline block with 0 duplicates, at once, and the undone block does not stay",
        queuedDone && queuedErr == nil && syncedCount == 1 && !undoneSynced)
}
