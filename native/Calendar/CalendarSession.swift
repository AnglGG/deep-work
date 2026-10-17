import Foundation

enum CalendarSession {
    static func failure(_ message: String) -> NSError { NSError(domain: "DeepWork.Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    static func date(_ value: Any?) -> Date {
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value as? String ?? "") ?? Date()
    }
    static func title(_ s: [String: Any]) -> String { let goal = s["objective"] as? String ?? ""; return goal.isEmpty ? "Deep work" : "Deep work · " + goal }
    static func notes(_ s: [String: Any]) -> String {
        let minutes = (s["elapsedMs"] as? Double ?? 0) / 60000
        let quality = [1: "Dispersa", 2: "A ratos", 3: "Profunda"][s["quality"] as? Int ?? 0] ?? ""
        var lines = ["Minutos efectivos: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), minutes))", "Valoración: \(quality)", "Distracciones: \(s["interruptions"] as? Int ?? 0)"]
        if let result = s["result"] as? String, !result.isEmpty { lines.append("Resultado: " + result) }
        return lines.joined(separator: "\n")
    }
}
