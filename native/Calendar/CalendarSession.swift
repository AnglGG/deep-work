import Foundation

private struct CalendarChoice {
    let id: String
    let title: String
    let source: String

    init?(_ value: [String: String]) {
        guard let id = value[StateKey.id.rawValue], !id.isEmpty,
              let title = value[StateKey.title.rawValue], !title.isEmpty else { return nil }
        self.id = id
        self.title = title
        self.source = value[StateKey.source.rawValue] ?? ""
    }
}

enum CalendarSession {
    static func configuration(
        calendars: [[String: String]],
        defaultID: String,
        previous: String
    ) throws -> [String: Any] {
        let choices = calendars.compactMap(CalendarChoice.init)
        let google = choices.first {
            let source = $0.source.lowercased()
            return source.contains("google") || source.contains("gmail")
        }
        let fallback = choices.first { $0.id == defaultID } ?? choices.first
        let selected = choices.first { $0.id == previous } ?? (previous.isEmpty ? google ?? fallback : fallback)
        guard let selected else { throw failure("no hay calendarios editables.") }
        return [
            "calendars": calendars, "calendarID": selected.id,
            "warning": !previous.isEmpty && previous != selected.id
                ? "El calendario elegido ya no está disponible. Se usará \(selected.title)." : "",
        ]
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "DeepWork.Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    static func date(_ value: Any?) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value as? String ?? "") ?? Date()
    }
    static func title(_ session: [String: Any]) -> String {
        let goal = session["objective"] as? String ?? ""
        return goal.isEmpty ? "Deep work" : "Deep work · " + goal
    }
    static func notes(_ session: [String: Any]) -> String {
        let minutes = (session["elapsedMs"] as? Double ?? 0) / 60000
        let quality = [1: "Dispersa", 2: "A ratos", 3: "Profunda"][session["quality"] as? Int ?? 0] ?? ""
        var lines = [
            "Minutos efectivos: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), minutes))",
            "Valoración: \(quality)", "Distracciones: \(session["interruptions"] as? Int ?? 0)",
        ]
        if let result = session["result"] as? String, !result.isEmpty { lines.append("Resultado: " + result) }
        return lines.joined(separator: "\n")
    }
}
