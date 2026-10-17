import Foundation
import EventKit

/// The fake implements the same operations and persists independently of web state.
/// --verify never constructs an EKEventStore.
@MainActor
final class CalendarController {
    let fakeURL: URL?
    private var store: EKEventStore?
    private var fake: [String: Any] = [:]
    init(fakeURL: URL?) {
        self.fakeURL = fakeURL
        if let url = fakeURL {
            fake = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [
                "allowed": true, "requests": 0, "creates": 0, "deletes": 0, "events": [:],
                "calendars": [["id": "local", "title": "Personal", "source": "En mi Mac"], ["id": "google", "title": "Trabajo", "source": "Google · angel@gmail.com"]], "defaultID": "local"]
        }
    }
    private func saveFake() {
        guard let url = fakeURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: fake, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }
    private var eventStore: EKEventStore {
        if store == nil { store = EKEventStore() }
        return store!
    }
    private var allowed: Bool { fakeURL != nil ? fake["allowed"] as? Bool == true : EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let action = request["action"] as? String ?? ""
        if action == "fixture", fakeURL != nil {
            for (key, value) in request["values"] as? [String: Any] ?? [:] { fake[key] = value }
            saveFake(); reply(fake); return
        }
        if action == "inspect", fakeURL != nil { reply(fake); return }
        if action == "configure", request["ask"] as? Bool == true {
            if fakeURL != nil {
                fake["requests"] = (fake["requests"] as? Int ?? 0) + 1; saveFake()
            } else if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                eventStore.requestFullAccessToEvents { _, _ in
                    Task { @MainActor in var next = request; next["ask"] = false; self.handle(next, reply: reply) }
                }
                return
            }
        }
        guard allowed else { reply(["error": "sin permiso. Activa el acceso completo en Ajustes del Sistema."]); return }
        do {
            if action == "configure" {
                let calendars: [[String: String]]
                let defaultID: String
                if fakeURL != nil {
                    calendars = fake["calendars"] as? [[String: String]] ?? []
                    defaultID = fake["defaultID"] as? String ?? ""
                } else {
                    calendars = eventStore.calendars(for: .event).filter { $0.allowsContentModifications }.map { ["id": $0.calendarIdentifier, "title": $0.title, "source": $0.source.title] }
                    defaultID = eventStore.defaultCalendarForNewEvents?.calendarIdentifier ?? ""
                }
                let previous = request["calendarID"] as? String ?? ""
                let google = calendars.first { let source = ($0["source"] ?? "").lowercased(); return source.contains("google") || source.contains("gmail") }
                let fallback = calendars.first { $0["id"] == defaultID } ?? calendars.first
                let selected = calendars.first { $0["id"] == previous } ?? (previous.isEmpty ? google ?? fallback : fallback)
                guard let selected else { throw failure("no hay calendarios editables.") }
                reply(["calendars": calendars, "calendarID": selected["id"]!, "warning": !previous.isEmpty && previous != selected["id"] ? "El calendario elegido ya no está disponible. Se usará \(selected["title"]!)." : ""])
                return
            }
            guard let session = request["session"] as? [String: Any], let id = session["id"] as? String else { throw failure("sesión no válida.") }
            let reference = session["calendarEvent"] as? [String: String] ?? [:]
            let calendarID = action == "save" ? (session["calendarTarget"] as? String ?? reference["calendarID"] ?? "") : (reference["calendarID"] ?? session["calendarTarget"] as? String ?? "")
            if fakeURL != nil {
                var events = fake["events"] as? [String: [String: Any]] ?? [:]
                if action == "exists" { reply(["exists": events[id] != nil]); return }
                if action == "delete" {
                    if !calendarID.isEmpty && !(fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID }) { throw failure("el calendario no existe; el borrado queda pendiente.") }
                    if events.removeValue(forKey: id) != nil { fake["deletes"] = (fake["deletes"] as? Int ?? 0) + 1 }
                    fake["events"] = events; saveFake(); reply([:]); return
                }
                guard (fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID }) else { throw failure("el calendario no existe.") }
                if fake["failSave"] as? Bool == true { throw failure("falló el guardado de prueba.") }
                if events[id] == nil { fake["creates"] = (fake["creates"] as? Int ?? 0) + 1 }
                events[id] = ["title": title(session), "start": session["startedAt"] ?? "", "end": session["endedAt"] ?? "", "notes": notes(session), "alarms": [], "calendarID": calendarID]
                fake["events"] = events; saveFake()
                reply(["event": ["externalID": "external-" + id, "eventID": "local-" + id, "calendarID": calendarID]]); return
            }
            let marker = URL(string: "deepwork://session/\(id)")!
            // Restrict external identifiers to their calendar; they can have multiple matches.
            var found: EKEvent?
            if let external = reference["externalID"], !external.isEmpty {
                found = eventStore.calendarItems(withExternalIdentifier: external).compactMap { $0 as? EKEvent }.first { $0.calendar.calendarIdentifier == calendarID }
            }
            if found == nil, let local = reference["eventID"], let event = eventStore.event(withIdentifier: local), event.calendar.calendarIdentifier == calendarID { found = event }
            let start = date(session["startedAt"]), end = date(session["endedAt"])
            // Marker survives a changed CalDAV/local ID and a crash between save and acknowledgement.
            if found == nil {
                let predicate = eventStore.predicateForEvents(withStart: start.addingTimeInterval(-1), end: max(end, start.addingTimeInterval(1)).addingTimeInterval(1), calendars: nil)
                found = eventStore.events(matching: predicate).first { $0.url == marker }
            }
            if action == "exists" { reply(["exists": found != nil]); return }
            if action == "delete" {
                if found == nil && !calendarID.isEmpty && eventStore.calendar(withIdentifier: calendarID) == nil { throw failure("el calendario no existe; el borrado queda pendiente.") }
                if let event = found { try eventStore.remove(event, span: .thisEvent, commit: true) }
                reply([:]); return
            }
            guard let calendar = eventStore.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else { throw failure("el calendario no existe o no permite cambios.") }
            let event = found ?? EKEvent(eventStore: eventStore)
            if found == nil {
                event.calendar = calendar; event.title = title(session); event.startDate = start; event.endDate = max(end, start)
                event.notes = notes(session); event.url = marker; event.alarms = []
                try eventStore.save(event, span: .thisEvent, commit: true)
            }
            reply(["event": ["externalID": event.calendarItemExternalIdentifier ?? "", "eventID": event.eventIdentifier ?? "", "calendarID": event.calendar.calendarIdentifier]])
        } catch { reply(["error": error.localizedDescription]) }
    }
    private func failure(_ message: String) -> NSError { NSError(domain: "DeepWork.Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    private func date(_ value: Any?) -> Date {
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value as? String ?? "") ?? Date()
    }
    private func title(_ s: [String: Any]) -> String { let goal = s["objective"] as? String ?? ""; return goal.isEmpty ? "Deep work" : "Deep work · " + goal }
    private func notes(_ s: [String: Any]) -> String {
        let minutes = (s["elapsedMs"] as? Double ?? 0) / 60000
        let quality = [1: "Dispersa", 2: "A ratos", 3: "Profunda"][s["quality"] as? Int ?? 0] ?? ""
        var lines = ["Minutos efectivos: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), minutes))", "Valoración: \(quality)", "Distracciones: \(s["interruptions"] as? Int ?? 0)"]
        if let result = s["result"] as? String, !result.isEmpty { lines.append("Resultado: " + result) }
        return lines.joined(separator: "\n")
    }
}
