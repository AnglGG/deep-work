import Foundation

/// The assistant server's read-only tools: listing for `tools/list` and argument validation for `tools/call`.
enum MCPLookupTools {
    static let threadDays = 1...60, searchDays = 1...90, messages = 1...30, meetingSpan = 62
    static let searchCharacters = 2...100, projectCharacters = 100, idCharacters = 200

    static let names = MCPLookup.tools

    static var list: [[String: Any]] {
        func object(_ properties: [String: Any], _ required: [String] = []) -> [String: Any] {
            ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
        }
        func integer(_ range: ClosedRange<Int>, _ description: String) -> [String: Any] {
            ["type": "integer", "minimum": range.lowerBound, "maximum": range.upperBound, "description": description]
        }
        let date: [String: Any] = ["type": "string", "pattern": "^\\d{4}-\\d{2}-\\d{2}$"]
        let readOnly = MCPTools.readOnly
        return [
            ["name": "t3_threads", "title": "Hilos recientes de T3 Code",
             "description": "Lista las conversaciones (hilos) de Ángel en T3 Code con actividad reciente, la más reciente primero: id, título, proyecto, última actividad, cuántos mensajes escribió él y si el hilo está marcado como completado. Solo lectura.",
             "inputSchema": object(["days": integer(threadDays, "Días hacia atrás desde ahora; por defecto 2."),
                                    "project": ["type": "string", "maxLength": projectCharacters, "description": "Parte del nombre del proyecto de T3 (por ejemplo «CutMax»)."]]),
             "annotations": readOnly],
            ["name": "t3_search", "title": "Buscar en hilos de T3 Code",
             "description": "Busca un texto (sin distinguir mayúsculas) en los mensajes de Ángel y de los agentes en T3 Code y devuelve los hilos y fragmentos que lo contienen, lo más reciente primero. Solo lectura.",
             "inputSchema": object(["text": ["type": "string", "minLength": searchCharacters.lowerBound, "maxLength": searchCharacters.upperBound],
                                    "days": integer(searchDays, "Días hacia atrás; por defecto 14.")], ["text"]),
             "annotations": readOnly],
            ["name": "t3_thread", "title": "Leer un hilo de T3 Code",
             "description": "Devuelve los últimos mensajes de un hilo de T3 Code (de Ángel y del agente), con su título y proyecto. Usa un id de t3_threads o t3_search. Solo lectura.",
             "inputSchema": object(["id": ["type": "string", "minLength": 1, "maxLength": idCharacters],
                                    "messages": integer(messages, "Cuántos mensajes recientes; por defecto 12.")], ["id"]),
             "annotations": readOnly],
            ["name": "notion_meetings", "title": "Reuniones de Notion",
             "description": "Devuelve las notas de las reuniones de Ángel en Notion (base «Reuniones»: dailies y otras) con título, día y texto, la más reciente primero. Solo lectura.",
             "inputSchema": object(["from": date.merging(["description": "Primer día AAAA-MM-DD; por defecto hace 7 días."]) { $1 },
                                    "to": date.merging(["description": "Último día AAAA-MM-DD; por defecto hoy."]) { $1 }]),
             "annotations": readOnly],
        ]
    }

    static func lookup(_ name: String, _ arguments: [String: Any], today: MCPDate) throws -> MCPLookup {
        switch name {
        case "t3_threads":
            try only(arguments, ["days", "project"])
            let project = try arguments["project"].map { try text($0, "project", 1...projectCharacters) }
            return .threads(days: try integer(arguments["days"], "days", threadDays) ?? 2, project: project)
        case "t3_search":
            try only(arguments, ["text", "days"])
            return .search(text: try text(arguments["text"], "text", searchCharacters),
                           days: try integer(arguments["days"], "days", searchDays) ?? 14)
        case "t3_thread":
            try only(arguments, ["id", "messages"])
            let id = try text(arguments["id"], "id", 1...idCharacters)
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ":_-.%"))
            guard id.unicodeScalars.allSatisfy({ $0.isASCII && allowed.contains($0) }) else {
                throw ToolInputError("id no es un id de hilo de T3 Code.")
            }
            return .thread(id: id, messages: try integer(arguments["messages"], "messages", messages) ?? 12)
        default:
            try only(arguments, ["from", "to"])
            let to = try arguments["to"].map { try date($0, "to") } ?? today
            let from = try arguments["from"].map { try date($0, "from") } ?? MCPDate.offset(to, days: -7)
            guard from <= to else { throw ToolInputError("from debe ser anterior o igual a to.") }
            guard MCPDate.offset(from, days: meetingSpan) >= to else { throw ToolInputError("Como máximo \(meetingSpan) días por consulta.") }
            return .meetings(from: from, to: to)
        }
    }

    private static func only(_ arguments: [String: Any], _ allowed: Set<String>) throws {
        if let extra = arguments.keys.sorted().first(where: { !allowed.contains($0) }) { throw ToolInputError("Campo no admitido: \(extra).") }
    }

    private static func text(_ value: Any?, _ name: String, _ length: ClosedRange<Int>) throws -> String {
        guard let raw = value as? String else { throw ToolInputError("\(name) debe ser texto.") }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard length.contains(trimmed.count) else { throw ToolInputError("\(name) debe tener entre \(length.lowerBound) y \(length.upperBound) caracteres.") }
        guard !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw ToolInputError("\(name) no puede contener saltos de línea ni caracteres de control.")
        }
        return trimmed
    }

    private static func integer(_ value: Any?, _ name: String, _ range: ClosedRange<Int>) throws -> Int? {
        guard let value else { return nil }
        guard let number = JSONValue.integer(value), range.contains(number) else {
            throw ToolInputError("\(name) debe ser un entero entre \(range.lowerBound) y \(range.upperBound).")
        }
        return number
    }

    private static func date(_ value: Any, _ name: String) throws -> MCPDate {
        guard let raw = value as? String, let day = MCPDate(raw) else { throw ToolInputError("\(name) debe ser una fecha real AAAA-MM-DD.") }
        return day
    }
}

extension MCPDate {
    /// The day `days` away (negative: earlier), on the Gregorian calendar.
    static func offset(_ date: MCPDate, days: Int) -> MCPDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day))!
        return MCPDate(calendar.date(byAdding: .day, value: days, to: start)!, timeZone: calendar.timeZone)
    }
}
