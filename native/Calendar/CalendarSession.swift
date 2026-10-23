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
        let choices = calendars.filter { $0["writable"] != "false" }.compactMap(CalendarChoice.init)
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

    // Strict range parsing at the native boundary; EventKit predicates are limited to four years.
    static func readRange(_ request: [String: Any], now: Date = Date()) throws -> (start: Date, end: Date) {
        func parse(_ key: String, fallback: Date) throws -> Date {
            guard let value = request[key] else { return fallback }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let text = value as? String,
                  let date = formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
            else { throw failure("rango de calendario no válido.") }
            return date
        }
        let start = try parse("start", fallback: now)
        let end = try parse("end", fallback: start.addingTimeInterval(7 * 86400))
        guard end > start, end.timeIntervalSince(start) <= 4 * 365 * 86400 else {
            throw failure("rango de calendario no válido (máximo cuatro años).")
        }
        return (start, end)
    }

    static func sameDate(_ value: String?, _ target: String?) -> Bool {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let value, let target, let lhs = formatter.date(from: value), let rhs = formatter.date(from: target) else { return false }
        return abs(lhs.timeIntervalSince(rhs)) < 1
    }

    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func upcoming(_ events: [[String: Any]], calendarID: String, now: Date) -> [String: Any]? {
        events.filter {
            ($0["calendarID"] as? String) == calendarID && $0["allDay"] as? Bool != true
                && !($0["url"] as? String ?? "").hasPrefix("deepwork://session/")
                && !($0["notes"] as? String ?? "").contains("deepwork-session:")
                && date($0["end"]) > now && date($0["start"]) < now.addingTimeInterval(7 * 86400)
        }.sorted {
            let lhs = date($0["start"]), rhs = date($1["start"])
            return lhs == rhs ? ($0["eventID"] as? String ?? "") < ($1["eventID"] as? String ?? "") : lhs < rhs
        }.first
    }

    static func plannedNotes(_ session: [String: Any], plan: [String: Any]) -> String {
        let original = plan["notes"] as? String ?? ""
        return (original.isEmpty ? "" : original + "\n\n")
            + "Previsto: \(plan["start"] as? String ?? "") – \(plan["end"] as? String ?? "")\n"
            + notes(session) + "\ndeepwork-session:" + (session["id"] as? String ?? "")
    }

    // Compare the full fields we change. An external edit stays pending instead of being overwritten.
    static func plannedWrite(_ session: [String: Any], current: [String: Any], restoring: Bool) throws -> [String: String] {
        guard let plan = session["plannedEvent"] as? [String: Any] else { throw failure("bloque previsto no válido.") }
        let reference = session["calendarEvent"] as? [String: String] ?? [:]
        let original = ["start": plan["start"] as? String ?? "", "end": plan["end"] as? String ?? "", "notes": plan["notes"] as? String ?? ""]
        let recorded = ["start": session["startedAt"] as? String ?? "", "end": session["endedAt"] as? String ?? "", "notes": plannedNotes(session, plan: plan)]
        let written = ["start": reference["writtenStart"] ?? "", "end": reference["writtenEnd"] ?? "", "notes": reference["writtenNotes"] ?? ""]
        let fields = ["start", "end", "notes"]
        let matches = { (expected: [String: String]) in fields.allSatisfy { key in
            guard let value = current[key] as? String, let target = expected[key] else { return false }
            if key == "notes" { return value == target }
            // EventKit stores calendar dates with second precision on some sources.
            return sameDate(value, target)
        } }
        let attempt = session["calendarAttempt"] as? [String: Any] ?? [:]
        let attempted = ["start": attempt["startedAt"] as? String ?? "", "end": attempt["endedAt"] as? String ?? "", "notes": plannedNotes(attempt, plan: plan)]
        guard matches(original) || matches(recorded) || matches(written) || matches(attempted) else {
            throw failure("el evento cambió en Calendario. No se ha sobrescrito; la sincronización queda pendiente.")
        }
        return restoring ? original : recorded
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
        if session["segmentOpen"] as? Bool == true { return "En curso" }
        let minutes = (session["elapsedMs"] as? Double ?? 0) / 60000
        let quality = [1: "Dispersa", 2: "A ratos", 3: "Profunda"][session["quality"] as? Int ?? 0] ?? ""
        var lines = [
            "Minutos efectivos: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), minutes))",
        ]
        if let index = session["segmentIndex"] as? Int { lines.append("Tramo: \(index)") }
        if !quality.isEmpty { lines.append("Valoración: " + quality) }
        if session["sessionSummary"] as? Bool == true, let total = session["sessionElapsedMs"] as? Double {
            lines.append("Sesión: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), total / 60000)) min efectivos")
        }
        if let result = session["result"] as? String, !result.isEmpty { lines.append("Resultado: " + result) }
        return lines.joined(separator: "\n")
    }
}

// Shared by EventKit and the isolated fixture so the actual debounce is exercised offline.
@MainActor
final class CalendarChangeNotifier {
    var onChange: (CalendarChangeReason) -> Void = { _ in }
    private var pending: Task<Void, Never>?
    private let delay: UInt64
    init(delay: UInt64 = 300_000_000) { self.delay = delay }
    private var suppressedUntil = Date.distantPast
    func suppressOwnChanges(for seconds: TimeInterval = 1) {
        suppressedUntil = Date().addingTimeInterval(seconds)
        pending?.cancel()
    }
    func changed() {
        guard Date() >= suppressedUntil else { return }
        pending?.cancel()
        pending = Task { [weak self, delay] in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            self?.onChange(.storeChanged)
        }
    }
}
