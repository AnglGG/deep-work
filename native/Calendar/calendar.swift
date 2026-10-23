import EventKit
import Foundation

@MainActor
final class CalendarController: CalendarHandling {
    var onChange: (CalendarChangeReason) -> Void = { _ in }
    private let changes = CalendarChangeNotifier()
    private var observer: NSObjectProtocol?
    private var store: EKEventStore?
    // Keep EventKit construction lazy so TCC access follows explicit configuration.
    private var eventStore: EKEventStore {
        if store == nil {
            let created = EKEventStore()
            store = created
            changes.onChange = { [weak self] reason in self?.onChange(reason) }
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: created, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.changes.changed() }
            }
        }
        return store!
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    private var calendarOptions: [[String: String]] {
        eventStore.calendars(for: .event).map {
            ["id": $0.calendarIdentifier, "title": $0.title, "source": $0.source.title,
             "writable": $0.allowsContentModifications ? "true" : "false"]
        }
    }
    private func ownedWithoutGuests(_ event: EKEvent) -> Bool {
        CalendarSession.ownedWithoutGuests(["isOwn": event.organizer == nil || event.organizer?.isCurrentUser == true,
            "hasOtherAttendees": event.attendees?.contains { !$0.isCurrentUser } ?? false,
            "editable": event.calendar.allowsContentModifications, "cancelled": event.status == .canceled,
            "declined": event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false])
    }
    private var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let requestedAction = request["action"] as? String ?? ""
        let action = requestedAction == CalendarAction.saveSegment.rawValue ? CalendarAction.save.rawValue
            : requestedAction == CalendarAction.deleteSegment.rawValue ? CalendarAction.delete.rawValue : requestedAction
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
            _ = try CalendarOccurrence.scope(request)
            if action == CalendarAction.configure.rawValue {
                let calendars = calendarOptions
                let defaultID = eventStore.defaultCalendarForNewEvents?.calendarIdentifier ?? ""
                reply(
                    try CalendarSession.configuration(
                        calendars: calendars, defaultID: defaultID, previous: request["calendarID"] as? String ?? ""))
                return
            }
            if action == CalendarAction.upcoming.rawValue {
                if request["refreshSources"] as? Bool == true {
                    eventStore.refreshSourcesIfNecessary()
                    // EventKit has no completion callback. Yield to the UI, then refetch objects;
                    // later source arrivals also trigger EKEventStoreChanged.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        var next = request
                        next["refreshSources"] = false
                        self.handle(next, reply: reply)
                    }
                    return
                }
                let id = request["calendarID"] as? String ?? ""
                let ids = Array(Set(request["calendarVisibleIDs"] as? [String] ?? [id]))
                let range = try CalendarSession.readRange(request)
                // No EKObject is retained across calls and every write commits immediately.
                // Fetch without reset: reset itself emits EKEventStoreChanged.
                let calendars = ids.compactMap { eventStore.calendar(withIdentifier: $0) }
                let warning = calendars.count == Set(ids).count ? "" : "Se han omitido calendarios visibles que ya no están disponibles."
                let now = Date()
                let predicate = eventStore.predicateForEvents(withStart: range.start, end: range.end, calendars: calendars)
                let events = (calendars.isEmpty ? [] : eventStore.events(matching: predicate)).map { snapshot($0) }
                reply(["warning": warning, "calendars": calendarOptions, "events": events, "event": CalendarSession.upcoming(events, calendarID: id, now: now) as Any? ?? NSNull()])
                return
            }
            if [CalendarAction.createOccurrence.rawValue, CalendarAction.updateOccurrence.rawValue, CalendarAction.deleteOccurrence.rawValue].contains(action) {
                reply(try editOccurrence(request, action: action)); return
            }
            if action == CalendarAction.undoOccurrence.rawValue {
                guard let token = request["undoToken"] as? String, let undo = lastUndo, token == undo.token else {
                    throw CalendarSession.failure("No hay una edición que deshacer.")
                }
                let result = try undo.apply(); lastUndo = nil; reply(result); return
            }
            if action == CalendarAction.moveOccurrence.rawValue {
                guard let expected = request["event"] as? [String: Any],
                      let calendarID = expected["calendarID"] as? String,
                      let calendar = eventStore.calendar(withIdentifier: calendarID) else {
                    throw CalendarSession.failure("El calendario ya no está disponible.")
                }
                let start = CalendarSession.date(expected["start"])
                let predicate = eventStore.predicateForEvents(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(1), calendars: [calendar])
                guard let event = eventStore.events(matching: predicate).first(where: {
                    CalendarSession.sameDate(CalendarSession.timestamp($0.startDate), expected["start"] as? String)
                        && ($0.eventIdentifier == expected["eventID"] as? String
                            || ($0.calendarItemExternalIdentifier != nil && $0.calendarItemExternalIdentifier == expected["externalID"] as? String))
                }) else { throw CalendarSession.failure("El evento ya no está disponible.") }
                let current: [String: Any] = ["start": CalendarSession.timestamp(event.startDate), "end": CalendarSession.timestamp(event.endDate),
                    "title": event.title ?? "", "notes": event.notes ?? "", "url": event.url?.absoluteString ?? "",
                    "isOwn": ownedWithoutGuests(event), "editable": event.calendar.allowsContentModifications]
                let fields = try CalendarSession.moveFields(request, current: current)
                event.startDate = CalendarSession.date(fields["start"]); event.endDate = CalendarSession.date(fields["end"])
                try eventStore.save(event, span: .thisEvent, commit: true)
                var moved = expected; moved["start"] = fields["start"]; moved["end"] = fields["end"]
                moved["eventID"] = event.eventIdentifier ?? ""; moved["externalID"] = event.calendarItemExternalIdentifier ?? ""
                reply(["event": moved]); return
            }
            guard let session = request["session"] as? [String: Any], let id = session["id"] as? String else {
                throw CalendarSession.failure("sesión no válida.")
            }
            if let plan = session["plannedEvent"] as? [String: Any],
                (session["calendarEvent"] as? [String: String])?["separate"] != "true" {
                let calendarID = plan["calendarID"] as? String ?? ""
                let externalID = plan["externalID"] as? String ?? ""
                let reference = session["calendarEvent"] as? [String: String] ?? [:]
                let starts = Set([plan["start"] as? String ?? "", reference["writtenStart"] ?? "", session["startedAt"] as? String ?? ""].filter { !$0.isEmpty })
                // Resolve the occurrence as well as the identifier; recurring events can share IDs.
                var candidates: [EKEvent] = []
                if let calendar = eventStore.calendar(withIdentifier: calendarID) {
                    for start in starts {
                        let date = CalendarSession.date(start)
                        let predicate = eventStore.predicateForEvents(withStart: date.addingTimeInterval(-1), end: date.addingTimeInterval(1), calendars: [calendar])
                        candidates += eventStore.events(matching: predicate)
                    }
                }
                let event = candidates.first { event in
                    starts.contains { CalendarSession.sameDate($0, CalendarSession.timestamp(event.startDate)) }
                        && (event.eventIdentifier == plan["eventID"] as? String
                            || (!externalID.isEmpty && event.calendarItemExternalIdentifier == externalID))
                }
                if action == CalendarAction.exists.rawValue { reply(["exists": event != nil]); return }
                guard let event else {
                    throw CalendarSession.failure("conflicto: el evento previsto ya no existe o no permite cambios; no se creará un duplicado.")
                }
                if !ownedWithoutGuests(event) {
                    var separate = session
                    separate.removeValue(forKey: "plannedEvent")
                    separate["calendarEvent"] = ["separate": "true"]
                    var next = request; next["session"] = separate
                    handle(next) { result in
                        var result = result
                        if var reference = result["event"] as? [String: String] {
                            reference["separate"] = "true"; result["event"] = reference
                        }
                        reply(result)
                    }
                    return
                }
                let current: [String: Any] = ["title": event.title ?? "", "start": CalendarSession.timestamp(event.startDate), "end": CalendarSession.timestamp(event.endDate), "notes": event.notes ?? ""]
                let restoring = action == CalendarAction.delete.rawValue
                let fields = try CalendarSession.plannedWrite(session, current: current, restoring: restoring)
                event.startDate = CalendarSession.date(fields["start"])
                event.endDate = CalendarSession.date(fields["end"])
                event.notes = fields["notes"]
                // Preserve title, URL, attendees, location and alarms of the owner's event.
                try eventStore.save(event, span: .thisEvent, commit: true)
                reply(restoring ? [:] : ["event": ["eventID": event.eventIdentifier ?? "", "externalID": event.calendarItemExternalIdentifier ?? "",
                    "calendarID": calendarID, "writtenTitle": event.title ?? "", "writtenStart": fields["start"] ?? "", "writtenEnd": fields["end"] ?? "", "writtenNotes": fields["notes"] ?? ""]])
                return
            }
            let reference = session["calendarEvent"] as? [String: String] ?? [:]
            let calendarID =
                action == CalendarAction.save.rawValue
                ? (session["calendarTarget"] as? String ?? reference["calendarID"] ?? "")
                : (reference["calendarID"] ?? session["calendarTarget"] as? String ?? "")
            let suffix = session["legacyMarker"] as? Bool == true ? "" : (session["segmentIndex"] as? Int).map { "/\($0)" } ?? ""
            let marker = URL(string: "deepwork://session/\(id)\(suffix)")!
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
                if let event = found {
                    guard ownedWithoutGuests(event) else { throw CalendarSession.failure("Solo lectura: evento ajeno o con invitados.") }
                    try CalendarSession.validateSegmentWrite(session, current: snapshot(event))
                    try CalendarOccurrence.validateDeletion(snapshot(event))
                    try eventStore.remove(event, span: .thisEvent, commit: true)
                }
                reply([:])
                return
            }
            guard let calendar = eventStore.calendar(withIdentifier: calendarID), calendar.allowsContentModifications
            else { throw CalendarSession.failure("el calendario no existe o no permite cambios.") }
            let event = found ?? EKEvent(eventStore: eventStore)
            if found == nil { event.calendar = calendar }
            if let found {
                guard ownedWithoutGuests(found) else { throw CalendarSession.failure("Solo lectura: evento ajeno o con invitados.") }
                try CalendarSession.validateSegmentWrite(session, current: ["start": CalendarSession.timestamp(found.startDate), "end": CalendarSession.timestamp(found.endDate), "title": found.title ?? "", "notes": found.notes ?? ""])
            }
            event.title = CalendarSession.title(session)
            event.startDate = start
            event.endDate = max(end, start)
            event.notes = CalendarSession.notes(session)
            event.url = marker
            event.alarms = []
            try eventStore.save(event, span: .thisEvent, commit: true)
            reply([
                "event": [
                    "externalID": event.calendarItemExternalIdentifier ?? "", "eventID": event.eventIdentifier ?? "",
                    "calendarID": event.calendar.calendarIdentifier,
                    "separate": reference["separate"] ?? "false",
                ].merging(CalendarSession.writtenReference(CalendarSession.segmentFields(session))) { _, new in new }
            ])
        } catch { reply(["error": error.localizedDescription]) }
    }
    private var lastUndo: (token: String, apply: () throws -> [String: Any])?
    private func snapshot(_ event: EKEvent) -> [String: Any] {
        CalendarOccurrence.expose([
            "eventID": event.eventIdentifier ?? "", "externalID": event.calendarItemExternalIdentifier ?? "",
            "seriesID": event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? "",
            "originalStart": CalendarSession.timestamp(event.occurrenceDate ?? event.startDate),
            "calendarID": event.calendar.calendarIdentifier, "calendarTitle": event.calendar.title,
            "title": event.title ?? "Sin título", "start": CalendarSession.timestamp(event.startDate),
            "end": CalendarSession.timestamp(event.endDate), "notes": event.notes ?? "", "url": event.url?.absoluteString ?? "",
            "location": event.location ?? "", "allDay": event.isAllDay, "recurrent": event.hasRecurrenceRules || event.isDetached || event.occurrenceDate != nil,
            "lastModified": event.lastModifiedDate.map(CalendarSession.timestamp) ?? "",
            "editable": event.calendar.allowsContentModifications,
            "isOwn": event.organizer == nil || event.organizer?.isCurrentUser == true,
            "hasOtherAttendees": event.attendees?.contains { !$0.isCurrentUser } ?? false,
            "cancelled": event.status == .canceled,
            "declined": event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false])
    }
    private func occurrence(_ expected: [String: Any]) throws -> EKEvent {
        guard let id = expected["calendarID"] as? String, let calendar = eventStore.calendar(withIdentifier: id) else {
            throw CalendarSession.failure("El calendario ya no está disponible.")
        }
        let date = CalendarSession.date(expected["start"])
        let predicate = eventStore.predicateForEvents(withStart: date.addingTimeInterval(-1), end: date.addingTimeInterval(1), calendars: [calendar])
        guard let event = eventStore.events(matching: predicate).first(where: {
            snapshot($0)["occurrenceKey"] as? String == expected["occurrenceKey"] as? String
        }) else { throw CalendarSession.failure("conflicto: la ocurrencia ya no está disponible.") }
        return event
    }
    private func editOccurrence(_ request: [String: Any], action: String) throws -> [String: Any] {
        let creating = action == CalendarAction.createOccurrence.rawValue
        let deleting = action == CalendarAction.deleteOccurrence.rawValue
        let scope = try CalendarOccurrence.scope(request)
        let span: EKSpan = .thisEvent
        let event: EKEvent
        if creating {
            guard let id = request["calendarID"] as? String,
                  let calendar = eventStore.calendar(withIdentifier: id), calendar.allowsContentModifications else {
                throw CalendarSession.failure("El calendario destino no permite crear eventos.")
            }
            event = EKEvent(eventStore: eventStore); event.calendar = calendar
        } else {
            guard let expected = request["event"] as? [String: Any] else { throw CalendarSession.failure("Evento no válido.") }
            event = try occurrence(expected)
            try CalendarOccurrence.validate(request, current: snapshot(event))
        }
        if deleting { try CalendarOccurrence.validateDeletion(snapshot(event)) }
        let before = creating ? [:] : snapshot(event)
        // Copy the owner's optional fields for a deletion undo; no stale EKEvent is retained.
        let alarms = event.alarms, location = event.location, url = event.url, allDay = event.isAllDay
        if deleting { try eventStore.remove(event, span: span, commit: true) }
        else {
            let fields = try CalendarOccurrence.fields(request)
            event.title = fields["title"] as? String; event.startDate = CalendarSession.date(fields["start"])
            event.endDate = CalendarSession.date(fields["end"])
            try eventStore.save(event, span: span, commit: true)
        }
        let after = deleting ? [:] : snapshot(event), token = UUID().uuidString
        lastUndo = (token, { [weak self] in
            guard let self else { throw CalendarSession.failure("La edición ya no está disponible.") }
            if deleting {
                // A matching restored occurrence means an external actor already restored it.
                if (try? self.occurrence(before)) != nil { throw CalendarSession.failure("conflicto: el evento reapareció en Calendario.") }
                guard let calendar = self.eventStore.calendar(withIdentifier: before["calendarID"] as? String ?? ""), calendar.allowsContentModifications else {
                    throw CalendarSession.failure("El calendario ya no permite restaurar.")
                }
                let restored = EKEvent(eventStore: self.eventStore); restored.calendar = calendar
                restored.title = before["title"] as? String; restored.notes = before["notes"] as? String
                restored.startDate = CalendarSession.date(before["start"]); restored.endDate = CalendarSession.date(before["end"])
                restored.location = location; restored.url = url; restored.isAllDay = allDay; restored.alarms = alarms
                try self.eventStore.save(restored, span: .thisEvent, commit: true)
                return ["event": self.snapshot(restored)]
            }
            var inverse: [String: Any] = ["event": after, "expectedVersion": after["version"] ?? "", "scope": scope]
            if !creating { inverse["fields"] = before }
            return try self.editOccurrence(inverse, action: creating ? CalendarAction.deleteOccurrence.rawValue : CalendarAction.updateOccurrence.rawValue)
        })
        return ["event": deleting ? NSNull() : after as Any, "undoToken": token]
    }

}
