import EventKit
import Foundation

@MainActor
final class CalendarController: CalendarHandling {
    private var store: EKEventStore?
    // Keep EventKit construction lazy so TCC access follows explicit configuration.
    private var eventStore: EKEventStore {
        if store == nil { store = EKEventStore() }
        return store!
    }
    private var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let action = request["action"] as? String ?? ""
        if action == CalendarAction.configure.rawValue, request["ask"] as? Bool == true {
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                eventStore.requestFullAccessToEvents { _, _ in
                    Task { @MainActor in
                        var next = request
                        next["ask"] = false
                        self.handle(next, reply: reply)
                    }
                }
                return
            }
        }
        guard allowed else {
            reply(["error": "sin permiso. Activa el acceso completo en Ajustes del Sistema."])
            return
        }
        do {
            if action == CalendarAction.configure.rawValue {
                let calendars = eventStore.calendars(for: .event).filter { $0.allowsContentModifications }.map {
                    ["id": $0.calendarIdentifier, "title": $0.title, "source": $0.source.title]
                }
                let defaultID = eventStore.defaultCalendarForNewEvents?.calendarIdentifier ?? ""
                reply(
                    try CalendarSession.configuration(
                        calendars: calendars, defaultID: defaultID, previous: request["calendarID"] as? String ?? ""))
                return
            }
            guard let session = request["session"] as? [String: Any], let id = session["id"] as? String else {
                throw CalendarSession.failure("sesión no válida.")
            }
            let reference = session["calendarEvent"] as? [String: String] ?? [:]
            let calendarID =
                action == CalendarAction.save.rawValue
                ? (session["calendarTarget"] as? String ?? reference["calendarID"] ?? "")
                : (reference["calendarID"] ?? session["calendarTarget"] as? String ?? "")
            let marker = URL(string: "deepwork://session/\(id)")!
            // Restrict external identifiers to their calendar; they can have multiple matches.
            var found: EKEvent?
            if let external = reference["externalID"], !external.isEmpty {
                found = eventStore.calendarItems(withExternalIdentifier: external).compactMap { $0 as? EKEvent }.first {
                    $0.calendar.calendarIdentifier == calendarID
                }
            }
            if found == nil, let local = reference["eventID"], let event = eventStore.event(withIdentifier: local),
                event.calendar.calendarIdentifier == calendarID
            {
                found = event
            }
            let start = CalendarSession.date(session["startedAt"])
            let end = CalendarSession.date(session["endedAt"])
            // Marker survives a changed CalDAV/local ID and a crash between save and acknowledgement.
            if found == nil {
                let predicate = eventStore.predicateForEvents(
                    withStart: start.addingTimeInterval(-1),
                    end: max(end, start.addingTimeInterval(1)).addingTimeInterval(1), calendars: nil)
                found = eventStore.events(matching: predicate).first { $0.url == marker }
            }
            if action == CalendarAction.exists.rawValue {
                reply(["exists": found != nil])
                return
            }
            if action == CalendarAction.delete.rawValue {
                if found == nil && !calendarID.isEmpty && eventStore.calendar(withIdentifier: calendarID) == nil {
                    throw CalendarSession.failure("el calendario no existe; el borrado queda pendiente.")
                }
                if let event = found { try eventStore.remove(event, span: .thisEvent, commit: true) }
                reply([:])
                return
            }
            guard let calendar = eventStore.calendar(withIdentifier: calendarID), calendar.allowsContentModifications
            else { throw CalendarSession.failure("el calendario no existe o no permite cambios.") }
            let event = found ?? EKEvent(eventStore: eventStore)
            if found == nil {
                event.calendar = calendar
                event.title = CalendarSession.title(session)
                event.startDate = start
                event.endDate = max(end, start)
                event.notes = CalendarSession.notes(session)
                event.url = marker
                event.alarms = []
                try eventStore.save(event, span: .thisEvent, commit: true)
            }
            reply([
                "event": [
                    "externalID": event.calendarItemExternalIdentifier ?? "", "eventID": event.eventIdentifier ?? "",
                    "calendarID": event.calendar.calendarIdentifier,
                ]
            ])
        } catch { reply(["error": error.localizedDescription]) }
    }
}
