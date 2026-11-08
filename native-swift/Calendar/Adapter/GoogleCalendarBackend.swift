import Foundation

/// Google Calendar through its API. Reads come from a per-calendar window kept fresh by polling
/// (`updatedMin`); writes are conditional on the event etag, so a change made elsewhere is never overwritten.
final class GoogleCalendarBackend: CalendarBackend {
    static let base = "https://www.googleapis.com/calendar/v3"
    struct Window { var range: CalendarRange, events: [CalendarEvent], checked: Date }
    let session: GoogleSession, clock: () -> Date, makeID: () -> String
    var onChange: () -> Void = {}
    var calendarList: [(option: CalendarOption, role: String)]?
    var windows: [String: Window] = [:]
    var timer: Timer?
    var polling = false
    /// Versions of the events held in `windows`; both change together on the main thread, so a
    /// write's If-Match is always the version of the content the write boundary revalidated.
    var etags: [String: String] = [:]
    /// Client ids of inserts whose outcome is unknown, reused by the next attempt (no duplicates).
    var pendingInserts: [String: String] = [:]

    init(session: GoogleSession, clock: @escaping () -> Date = Date.init, makeID: @escaping () -> String = GoogleCalendarBackend.newID) {
        self.session = session; self.clock = clock; self.makeID = makeID
    }
    deinit { timer?.invalidate() }
    /// Google event ids: base32hex (a–v, 0–9), 5–1024 characters.
    static func newID() -> String {
        let alphabet = Array("0123456789abcdefghijklmnopqrstuv")
        return "de" + String((0..<24).map { _ in alphabet[Int.random(in: 0..<32)] })
    }
    func startPolling(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, !self.polling else { return }
            self.polling = true; let current = self.windows
            DispatchQueue.global(qos: .utility).async { self.poll(current) }
        }
    }

    func calendars() throws -> [CalendarOption] {
        if let calendarList { return calendarList.map(\.option) }
        var items: [[String: Any]] = [], page: String?
        repeat {
            let json = try get("/users/me/calendarList", ["maxResults": "250", "pageToken": page])
            items += json["items"] as? [[String: Any]] ?? []; page = json["nextPageToken"] as? String
        } while page != nil
        let list = items.compactMap { item -> (CalendarOption, String)? in
            guard let id = item["id"] as? String else { return nil }
            let role = item["accessRole"] as? String ?? "reader"
            return (CalendarOption(id: id, title: item["summaryOverride"] as? String ?? item["summary"] as? String ?? id,
                source: "Google · " + session.account, writable: role == "owner" || role == "writer",
                isDefault: item["primary"] as? Bool == true), role)
        }
        calendarList = list
        return list.map(\.0)
    }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        try calendarIDs.flatMap { id -> [CalendarEvent] in
            if let window = windows[id], window.range.start <= start, window.range.end >= end {
                return window.events.filter { overlaps($0, start, end) }
            }
            let day = Calendar.current.startOfDay(for: clock())
            let wide = CalendarRange(start: min(start, day.addingTimeInterval(-35 * 86400)), end: max(end, day.addingTimeInterval(120 * 86400)))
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
        windows[id] = window; etags.merge(versions) { $1 }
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
        return (events, versions)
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
            } else { DispatchQueue.main.sync { windows[id]?.checked = now } }
        }
    }

    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        var body: [String: Any] = ["summary": value.title, "description": value.notes,
            "start": ["dateTime": CalendarDates.text(CalendarDates.parse(value.start)!)],
            "end": ["dateTime": CalendarDates.text(CalendarDates.parse(value.end)!)]]
        if !value.url.isEmpty { body["extendedProperties"] = ["private": ["deepworkURL": value.url]] }
        let json: [String: Any]
        if let expected {
            json = try write("PATCH", "/calendars/\(escape(expected.calendarID))/events/\(escape(expected.eventID))", body, etag: etags[expected.eventID])
        } else {
            let key = [value.calendarID, value.url.isEmpty ? value.title + "|" + value.start + "|" + value.end : value.url].joined(separator: "|")
            let id = pendingInserts[key] ?? makeID(); pendingInserts[key] = id
            body["id"] = id; body["reminders"] = ["useDefault": false, "overrides": [] as [Any]]
            do { json = try create(calendarID: value.calendarID, body: body) } catch {
                if case CalendarFailure.unavailable = error {} else { pendingInserts[key] = nil }
                throw error
            }
            pendingInserts[key] = nil
        }
        guard let event = snapshot(json, calendarID: expected?.calendarID ?? value.calendarID) else {
            throw CalendarFailure.unavailable("Google devolvió un evento no válido.")
        }
        store(event, etag: json["etag"] as? String)
        return event
    }
    /// A retry after a lost response sends the same client id; 409 means it already exists,
    /// unless it was deleted meanwhile (Google keeps deleted ids), which is a conflict.
    func create(calendarID: String, body: [String: Any]) throws -> [String: Any] {
        let path = "/calendars/\(escape(calendarID))/events", id = body["id"] as! String
        do { return try write("POST", path, body, etag: nil) } catch CalendarFailure.unavailable {
            do { return try write("POST", path, body, etag: nil) } catch CalendarFailure.conflict { return try existing(path + "/" + id) }
        } catch CalendarFailure.conflict { return try existing(path + "/" + id) }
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
        guard windows[event.calendarID] != nil else { return }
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
