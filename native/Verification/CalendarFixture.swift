import Foundation

@MainActor
final class CalendarFixture: CalendarHandling {
    private let url: URL
    private var fake: [String: Any] = [:]
    init(url: URL) {
        self.url = url
        do {
            fake = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [
                "allowed": true, "requests": 0, "creates": 0, "deletes": 0, "events": [:],
                "calendars": [["id": "local", "title": "Personal", "source": "En mi Mac"], ["id": "google", "title": "Trabajo", "source": "Google · angel@gmail.com"]], "defaultID": "local"]
        }
    }
    private func saveFake() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: fake, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }

    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let action = request["action"] as? String ?? ""
        if action == "fixture" {
            for (key, value) in request["values"] as? [String: Any] ?? [:] { fake[key] = value }
            saveFake(); reply(fake); return
        }
        if action == "inspect" { reply(fake); return }
        if action == "configure", request["ask"] as? Bool == true {
            fake["requests"] = (fake["requests"] as? Int ?? 0) + 1
            saveFake()
        }
        guard fake["allowed"] as? Bool == true else { reply(["error": "sin permiso. Activa el acceso completo en Ajustes del Sistema."]); return }
        do {
            if action == "configure" {
                let calendars = fake["calendars"] as? [[String: String]] ?? []
                let defaultID = fake["defaultID"] as? String ?? ""
                let previous = request["calendarID"] as? String ?? ""
                let google = calendars.first { let source = ($0["source"] ?? "").lowercased(); return source.contains("google") || source.contains("gmail") }
                let fallback = calendars.first { $0["id"] == defaultID } ?? calendars.first
                let selected = calendars.first { $0["id"] == previous } ?? (previous.isEmpty ? google ?? fallback : fallback)
                guard let selected else { throw CalendarSession.failure("no hay calendarios editables.") }
                reply(["calendars": calendars, "calendarID": selected["id"]!, "warning": !previous.isEmpty && previous != selected["id"] ? "El calendario elegido ya no está disponible. Se usará \(selected["title"]!)." : ""])
                return
            }
            guard let session = request["session"] as? [String: Any], let id = session["id"] as? String else { throw CalendarSession.failure("sesión no válida.") }
            let reference = session["calendarEvent"] as? [String: String] ?? [:]
            let calendarID = action == "save" ? (session["calendarTarget"] as? String ?? reference["calendarID"] ?? "") : (reference["calendarID"] ?? session["calendarTarget"] as? String ?? "")
                var events = fake["events"] as? [String: [String: Any]] ?? [:]
                if action == "exists" { reply(["exists": events[id] != nil]); return }
                if action == "delete" {
                    if !calendarID.isEmpty && !(fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID }) { throw CalendarSession.failure("el calendario no existe; el borrado queda pendiente.") }
                    if events.removeValue(forKey: id) != nil { fake["deletes"] = (fake["deletes"] as? Int ?? 0) + 1 }
                    fake["events"] = events; saveFake(); reply([:]); return
                }
                guard (fake["calendars"] as? [[String: String]] ?? []).contains(where: { $0["id"] == calendarID }) else { throw CalendarSession.failure("el calendario no existe.") }
                if fake["failSave"] as? Bool == true { throw CalendarSession.failure("falló el guardado de prueba.") }
                if events[id] == nil { fake["creates"] = (fake["creates"] as? Int ?? 0) + 1 }
                events[id] = ["title": CalendarSession.title(session), "start": session["startedAt"] ?? "", "end": session["endedAt"] ?? "", "notes": CalendarSession.notes(session), "alarms": [], "calendarID": calendarID]
                fake["events"] = events; saveFake()
                reply(["event": ["externalID": "external-" + id, "eventID": "local-" + id, "calendarID": calendarID]]); return

        } catch { reply(["error": error.localizedDescription]) }
    }
}
