import Foundation

// Shared write boundary for EventKit and the offline store. Never trusts web ownership.
enum CalendarOccurrence {
    static func expose(_ value: [String: Any]) -> [String: Any] {
        var result = value
        let original = value["originalStart"] as? String ?? value["start"] as? String ?? ""
        result["originalStart"] = original
        result["occurrenceKey"] = (value["eventID"] as? String ?? "") + "@" + original
        result["ownedWithoutGuests"] = CalendarSession.ownedWithoutGuests(value)
        result["recurrent"] = value["recurrent"] as? Bool ?? false
        let keys = ["eventID", "calendarID", "start", "end", "title", "notes", "url", "lastModified", "ownedWithoutGuests", "recurrent"]
        let fields = Dictionary(uniqueKeysWithValues: keys.map { ($0, result[$0] ?? NSNull()) })
        result["version"] = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]).base64EncodedString()) ?? ""
        return result
    }
    static func validate(_ request: [String: Any], current: [String: Any]) throws {
        guard CalendarSession.ownedWithoutGuests(current) else {
            throw CalendarSession.failure("Solo lectura: evento ajeno, con invitados o calendario no editable.")
        }
        guard !(current["url"] as? String ?? "").hasPrefix("deepwork://session/"),
              !(current["notes"] as? String ?? "").contains("deepwork-session:") else {
            throw CalendarSession.failure("Este tramo pertenece a una sesión de Deep Work.")
        }
        let exposed = expose(current)
        guard let expected = request["event"] as? [String: Any],
              expected["occurrenceKey"] as? String == exposed["occurrenceKey"] as? String,
              let version = request["expectedVersion"] as? String, !version.isEmpty,
              version == exposed["version"] as? String else {
            throw CalendarSession.failure("conflicto: el evento cambió en Calendario. Revisa la edición antes de aplicarla.")
        }
        _ = try scope(request)
    }
    static func scope(_ request: [String: Any]) throws -> String {
        let scope = request["scope"] as? String ?? "thisEvent"
        guard scope != "futureEvents" else { throw CalendarSession.failure("Los cambios de serie se hacen en Calendario de macOS.") }
        guard scope == "thisEvent" else { throw CalendarSession.failure("Alcance de recurrencia no válido.") }
        return scope
    }
    static func validateDeletion(_ current: [String: Any]) throws {
        guard current["recurrent"] as? Bool != true else {
            throw CalendarSession.failure("Los eventos recurrentes se eliminan en Calendario de macOS.")
        }
    }
    static func fields(_ request: [String: Any]) throws -> [String: Any] {
        guard let fields = request["fields"] as? [String: Any],
              let title = fields["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 180 else { throw CalendarSession.failure("Escribe un título de hasta 180 caracteres.") }
        let range = try CalendarSession.readRange(fields)
        guard fields["start"] != nil, fields["end"] != nil, range.end.timeIntervalSince(range.start) <= 7 * 86400 else {
            throw CalendarSession.failure("El final debe ser posterior al inicio (máximo siete días).")
        }
        return ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "start": CalendarSession.timestamp(range.start), "end": CalendarSession.timestamp(range.end)]
    }
}
