import Foundation

extension CalendarController {
    public func refresh() { refreshUpcoming(); refreshAgenda(); refreshSchedule() }
    public func refreshUpcoming() {
        upcoming = query(CalendarRange(start: clock(), end: clock().addingTimeInterval(2 * 86400)))
    }
    public func refreshAgenda() {
        let today = CalendarDates.range(clock())
        agenda = query(CalendarRange(start: today.start, end: Calendar.current.date(byAdding: .day, value: 2, to: today.start)!))
    }
    public func refreshSchedule() { schedule = query(range) }
    /// Triggers an immediate incremental delta sync and outbox drain on the underlying service.
    public func syncNow(force: Bool = false) { service.syncNow(force: force) }
    /// Informs the service whether the app is in foreground for adaptive refresh intervals.
    public func setForeground(_ foreground: Bool) { service.setForeground(foreground) }
    /// Visible calendars' events of any range (the organizer's planner and review), without moving `range`.
    public func events(in range: CalendarRange) -> CalendarQuery { query(range) }
    func query(_ range: CalendarRange) -> CalendarQuery {
        var result = CalendarQuery()
        guard settings.enabled else { return result }
        result.status = "loading"
        do {
            guard permission == .fullAccess else { throw CalendarFailure.permission }
            calendars = try service.calendars()
            let available = Set(calendars.map(\.id))
            let ids = settings.visibleIDs.filter { available.contains($0) }
            result.warning = ids.count == settings.visibleIDs.count ? "" : "Se han omitido calendarios visibles que ya no están disponibles."
            result.events = try service.read(start: range.start, end: range.end, calendarIDs: ids)
                .filter { ids.contains($0.calendarID) }.sorted { $0.start < $1.start }
            result.status = "ready"; result.updatedAt = clock(); result.syncing = service.refreshing
        } catch CalendarFailure.loading {
            result.status = "loading"
        } catch CalendarFailure.permission where service.signsIn {
            result.status = "signin"; result.error = "Google necesita volver a entrar."
        } catch { result.status = "error"; result.error = error.localizedDescription }
        return result
    }
    /// «Reconectar»: the service's own sign-in (Google's OAuth in the browser; the token goes to the keychain), then a
    /// fresh read. Only when access was lost; `completion(true)` once signed in again.
    public func reconnect(_ completion: @escaping (Bool) -> Void) {
        guard service.signsIn else { completion(false); return }
        service.requestPermission { [weak self] permission in
            guard let self else { return }
            if permission == .fullAccess { syncNow(force: true); refresh() }
            completion(permission == .fullAccess)
        }
    }
    public var syncText: String {
        if !syncError.isEmpty { return syncError }
        return queryText(schedule)
    }
    public func queryText(_ query: CalendarQuery) -> String {
        switch query.status {
        case "off": return "Calendario desconectado"
        case "loading": return "Actualizando…"
        case "error": return "No se pudo actualizar: " + query.error
        case "signin": return "Sin actualizar: Google necesita volver a entrar"
        case _ where query.syncing: return "Sincronizando…"
        default:
            let minutes = max(0, Int(clock().timeIntervalSince(query.updatedAt ?? clock()) / 60))
            return minutes == 0 ? "Actualizado hace un momento" : "Actualizado hace \(minutes) min"
        }
    }
    public func agendaDay(_ event: CalendarEvent) -> String {
        guard let date = CalendarDates.parse(event.start) else { return "" }
        if Calendar.current.isDate(date, inSameDayAs: clock()) { return "Hoy" }
        return "Mañana"
    }
    public var agendaEvents: [CalendarEvent] {
        agenda.events.filter { CalendarDates.valid($0) && !$0.isSegment && workKind($0) != "hidden" && (CalendarDates.parse($0.end) ?? .distantPast) > clock() }
    }
    func overrideKey(_ event: CalendarEvent) -> String {
        let id = [event.seriesID, event.externalID, event.eventID].first { !$0.isEmpty }
        return event.calendarID + (id.map { ":series:" + $0 } ?? ":title:" + event.title.trimmingCharacters(in: .whitespaces).lowercased())
    }
    public func workKind(_ event: CalendarEvent) -> String {
        let value = settings.overrides[overrideKey(event)] ?? "deep"
        return ["focus": "deep", "meeting": "shallow"][value] ?? value
    }
    public func eventKind(_ event: CalendarEvent) -> String? {
        guard CalendarDates.valid(event), !["hidden", "personal"].contains(workKind(event)) else { return nil }
        if event.eventType == "focusTime" || ["foco", "focus"].contains(event.calendarTitle.lowercased()) || event.title.contains("🎯") { return "focus" }
        let text = [event.location, event.notes, event.url].joined(separator: " ")
        let call = text.range(of: "meet\\.google\\.com|zoom\\.us|teams\\.|\\b(Meet|Zoom|Teams)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        return event.isOwn && !event.hasOtherAttendees && !call ? "focus" : "meeting"
    }
}
