import Foundation

@MainActor
final class CalendarFixture: CalendarHandling {
    var onChange: (CalendarChangeReason) -> Void = { _ in }
    private let changes = CalendarChangeNotifier()
    private let url: URL
    private var lastUndo: (token: String, before: [String: [String: Any]], after: [String: [String: Any]])?
    private var fake: [String: Any] = [:]
    init(url: URL) {
        self.url = url
        changes.onChange = { [weak self] reason in self?.onChange(reason) }
        fake =
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [
                "allowed": true, "requests": 0, "creates": 0, "deletes": 0, "events": [:],
                "calendars": [
                    ["id": "local", "title": "Personal", "source": "En mi Mac"],
                    ["id": "google", "title": "Trabajo", "source": "Google · angel@gmail.com"],
                ], "defaultID": "local",
            ]
    }
    private func saveFake() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: fake, options: [.prettyPrinted, .sortedKeys]).write(
            to: url, options: .atomic)
    }

    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let requestedAction = request["action"] as? String ?? ""
        let action = requestedAction == CalendarAction.saveSegment.rawValue ? CalendarAction.save.rawValue
            : requestedAction == CalendarAction.deleteSegment.rawValue ? CalendarAction.delete.rawValue : requestedAction
        if action == "fixture" {
            for (key, value) in request["values"] as? [String: Any] ?? [:] { fake[key] = value }
            saveFake()
            reply(fake)
            return
        }
        if action == "notifyChange" {
            changes.changed()
            reply([:])
            return
        }
        if action == "inspect" {
            reply(fake)
            return
        }
        if action == CalendarAction.configure.rawValue, request["ask"] as? Bool == true {
            fake["requests"] = (fake["requests"] as? Int ?? 0) + 1
            saveFake()
        }
        guard fake["allowed"] as? Bool == true else {
            reply(["error": "sin permiso. Activa el acceso completo en Ajustes del Sistema."])
            return
        }
        do {
            if action == CalendarAction.configure.rawValue {
                let calendars = fake["calendars"] as? [[String: String]] ?? []
                let defaultID = fake["defaultID"] as? String ?? ""
                reply(
                    try CalendarSession.configuration(
                        calendars: calendars, defaultID: defaultID, previous: request["calendarID"] as? String ?? ""))
                return
            }
            if action == CalendarAction.upcoming.rawValue {
                let id = request["calendarID"] as? String ?? ""
                let ids = request["calendarVisibleIDs"] as? [String] ?? [id]
                let calendars = fake["calendars"] as? [[String: String]] ?? []
                let warning = ids.allSatisfy({ id in calendars.contains { $0["id"] == id } }) ? "" : "Se han omitido calendarios visibles que ya no están disponibles."
                // Reads do not emit store notifications.
                let range = try CalendarSession.readRange(request)
                fake["reads"] = (fake["reads"] as? Int ?? 0) + 1
                if request["refreshSources"] as? Bool == true { fake["refreshes"] = (fake["refreshes"] as? Int ?? 0) + 1 }
                fake["lastRead"] = request
                saveFake()
                let availableIDs = Set(calendars.compactMap { $0["id"] })
                let managed = (fake["events"] as? [String: [String: Any]] ?? [:]).map { key, value -> [String: Any] in
                    var value = value
                    value["eventID"] = "local-" + key; value["externalID"] = "external-" + key
                    return value
                }
                let events = (Array((fake["plannedEvents"] as? [String: [String: Any]] ?? [:]).values) + managed).filter {
                    ids.contains($0["calendarID"] as? String ?? "") && availableIDs.contains($0["calendarID"] as? String ?? "") && CalendarSession.date($0["start"]) < range.end && CalendarSession.date($0["end"]) > range.start
                }
                let exposed = events.map { CalendarOccurrence.expose($0) }
                reply(["warning": warning, "calendars": calendars, "events": exposed, "event": CalendarSession.upcoming(events, calendarID: id, now: Date()) as Any? ?? NSNull()])
                return
            }
            if action == CalendarAction.undoOccurrence.rawValue {
                guard let undo = lastUndo, request["undoToken"] as? String == undo.token else { throw CalendarSession.failure("No hay una edición que deshacer.") }
                var events = fake["plannedEvents"] as? [String: [String: Any]] ?? [:]
                for key in Set(undo.before.keys).union(undo.after.keys) {
                    let current = events[key].map(CalendarOccurrence.expose)
                    let expected = undo.after[key].map(CalendarOccurrence.expose)
                    guard current?["version"] as? String == expected?["version"] as? String else { throw CalendarSession.failure("conflicto: el evento cambió antes de Deshacer.") }
                    if let current { guard CalendarSession.ownedWithoutGuests(current) else { throw CalendarSession.failure("Solo lectura: evento con invitados.") } }
                }
                for key in Set(undo.before.keys).union(undo.after.keys) { events[key] = undo.before[key] }
                fake["plannedEvents"] = events; lastUndo = nil; saveFake(); reply([:]); return
            }
            if [CalendarAction.createOccurrence.rawValue, CalendarAction.updateOccurrence.rawValue, CalendarAction.deleteOccurrence.rawValue].contains(action) {
                var events = fake["plannedEvents"] as? [String: [String: Any]] ?? [:]
                let creating = action == CalendarAction.createOccurrence.rawValue, deleting = action == CalendarAction.deleteOccurrence.rawValue
                let expected = request["event"] as? [String: Any] ?? [:]
                let key = creating ? UUID().uuidString : events.keys.first { CalendarOccurrence.expose(events[$0]!)["occurrenceKey"] as? String == expected["occurrenceKey"] as? String } ?? ""
                let scope = try CalendarOccurrence.scope(request)
                var before: [String: [String: Any]] = [:], after: [String: [String: Any]] = [:]
                let current = events[key] ?? [:]
                if !creating { try CalendarOccurrence.validate(request, current: current) }
                let calendarID = creating ? request["calendarID"] as? String ?? "" : current["calendarID"] as? String ?? ""
                guard (fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID && $0["writable"] != "false" }) else { throw CalendarSession.failure("El calendario destino no permite cambios.") }
                let fields = deleting ? [:] : try CalendarOccurrence.fields(request)
                let keys = scope == "futureEvents" && current["recurrent"] as? Bool == true ? events.keys.filter {
                    events[$0]?["seriesID"] as? String == current["seriesID"] as? String && events[$0]?["calendarID"] as? String == calendarID && CalendarSession.date(events[$0]?["start"]) >= CalendarSession.date(current["start"])
                } : [key]
                for id in keys {
                    if let event = events[id] {
                        guard CalendarSession.ownedWithoutGuests(event) else { throw CalendarSession.failure("Solo lectura: evento ajeno o con invitados.") }
                        before[id] = event
                    }
                    if deleting { events.removeValue(forKey: id); continue }
                    var edited = events[id] ?? ["eventID": id, "calendarID": calendarID, "isOwn": true, "editable": true, "notes": ""]
                    edited["originalStart"] = edited["originalStart"] ?? edited["start"] ?? fields["start"]
                    edited["title"] = fields["title"]
                    let offset = creating ? 0 : CalendarSession.date(edited["start"]).timeIntervalSince(CalendarSession.date(current["start"]))
                    edited["start"] = CalendarSession.timestamp(CalendarSession.date(fields["start"]).addingTimeInterval(offset))
                    edited["end"] = CalendarSession.timestamp(CalendarSession.date(fields["end"]).addingTimeInterval(offset))
                    edited["lastModified"] = UUID().uuidString
                    events[id] = edited; after[id] = edited
                }
                fake["plannedEvents"] = events
                let token = UUID().uuidString; lastUndo = (token, before, after); saveFake()
                reply(["event": events[key].map(CalendarOccurrence.expose) as Any? ?? NSNull(), "undoToken": token]); return
            }
            if action == CalendarAction.moveOccurrence.rawValue {
                guard let expected = request["event"] as? [String: Any], let key = expected["eventID"] as? String,
                      var events = fake["plannedEvents"] as? [String: [String: Any]], let event = events[key] else {
                    throw CalendarSession.failure("El evento ya no está disponible.")
                }
                let fields = try CalendarSession.moveFields(request, current: event)
                var moved = event; moved["start"] = fields["start"]; moved["end"] = fields["end"]
                events[key] = moved; fake["plannedEvents"] = events
                fake["moves"] = (fake["moves"] as? Int ?? 0) + 1; saveFake()
                reply(["event": moved]); return
            }
            guard let session = request["session"] as? [String: Any], let sessionID = session["id"] as? String else {
                throw CalendarSession.failure("sesión no válida.")
            }
            if fake["notifyOwnChanges"] as? Bool == true { changes.changed() }
            if let plan = session["plannedEvent"] as? [String: Any],
                (session["calendarEvent"] as? [String: String])?["separate"] != "true" {
                let key = plan["eventID"] as? String ?? ""
                var events = fake["plannedEvents"] as? [String: [String: Any]] ?? [:]
                if action == CalendarAction.exists.rawValue { reply(["exists": events[key] != nil]); return }
                guard var event = events[key], event["calendarID"] as? String == plan["calendarID"] as? String,
                    (fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == plan["calendarID"] as? String })
                else { throw CalendarSession.failure("conflicto: el evento previsto ya no existe o no permite cambios; no se creará un duplicado.") }
                if fake["failSave"] as? Bool == true { throw CalendarSession.failure("falló el guardado de prueba.") }
                if !CalendarSession.ownedWithoutGuests(event) {
                    var separate = session; separate.removeValue(forKey: "plannedEvent")
                    separate["calendarEvent"] = ["separate": "true"]
                    var next = request; next["session"] = separate
                    handle(next) { result in
                        var result = result
                        if var reference = result["event"] as? [String: String] { reference["separate"] = "true"; result["event"] = reference }
                        reply(result)
                    }
                    return
                }
                let restoring = action == CalendarAction.delete.rawValue
                let fields = try CalendarSession.plannedWrite(session, current: event, restoring: restoring)
                for (key, value) in fields { event[key] = value }
                events[key] = event
                fake["plannedEvents"] = events
                fake["updates"] = (fake["updates"] as? Int ?? 0) + 1
                saveFake()
                reply(restoring ? [:] : ["event": ["eventID": key, "externalID": plan["externalID"] as? String ?? "",
                    "calendarID": plan["calendarID"] as? String ?? "", "writtenTitle": event["title"] as? String ?? "", "writtenStart": fields["start"] ?? "", "writtenEnd": fields["end"] ?? "", "writtenNotes": fields["notes"] ?? ""]])
                return
            }
            let index = session["segmentIndex"] as? Int ?? 1
            let id = index == 1 ? sessionID : sessionID + "/" + String(index)
            let reference = session["calendarEvent"] as? [String: String] ?? [:]
            let calendarID =
                action == CalendarAction.save.rawValue
                ? (session["calendarTarget"] as? String ?? reference["calendarID"] ?? "")
                : (reference["calendarID"] ?? session["calendarTarget"] as? String ?? "")
            var events = fake["events"] as? [String: [String: Any]] ?? [:]
            if action == CalendarAction.exists.rawValue {
                reply(["exists": events[id] != nil])
                return
            }
            if action == CalendarAction.delete.rawValue {
                if !calendarID.isEmpty
                    && !(fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID })
                {
                    throw CalendarSession.failure("el calendario no existe; el borrado queda pendiente.")
                }
                if let current = events[id] {
                    guard CalendarSession.ownedWithoutGuests(current) else { throw CalendarSession.failure("Solo lectura: evento ajeno o con invitados.") }
                    try CalendarSession.validateSegmentWrite(session, current: current)
                }
                if events.removeValue(forKey: id) != nil { fake["deletes"] = (fake["deletes"] as? Int ?? 0) + 1 }
                fake["events"] = events
                saveFake()
                reply([:])
                return
            }
            guard (fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID }) else {
                throw CalendarSession.failure("el calendario no existe.")
            }
            if fake["failSave"] as? Bool == true { throw CalendarSession.failure("falló el guardado de prueba.") }
            if let current = events[id] {
                guard CalendarSession.ownedWithoutGuests(current) else { throw CalendarSession.failure("Solo lectura: evento ajeno o con invitados.") }
                try CalendarSession.validateSegmentWrite(session, current: current)
            }
            if events[id] == nil { fake["creates"] = (fake["creates"] as? Int ?? 0) + 1 }
            events[id] = [
                "isOwn": true, "editable": true,
                "title": CalendarSession.title(session), "start": session["startedAt"] ?? "",
                "end": session["endedAt"] ?? "", "notes": CalendarSession.notes(session), "alarms": [],
                "calendarID": calendarID, "url": "deepwork://session/" + (session["id"] as? String ?? "") + (session["legacyMarker"] as? Bool == true ? "" : (session["segmentIndex"] as? Int).map { "/\($0)" } ?? ""),
            ]
            fake["events"] = events
            saveFake()
            reply(["event": ["externalID": "external-" + id, "eventID": "local-" + id, "calendarID": calendarID, "separate": reference["separate"] ?? "false"].merging(CalendarSession.writtenReference(CalendarSession.segmentFields(session))) { _, new in new }])
            return

        } catch { reply(["error": error.localizedDescription]) }
    }
}
