import Foundation

/// A tool argument the agent got wrong; returned as a tool error so the agent can correct it.
struct ToolInputError: Error { let message: String; init(_ message: String) { self.message = message } }

enum ToolLimits {
    static let titleCharacters = 200, idCharacters = 200, projectCharacters = 100, summaryCharacters = 500
    static let taskChanges = 50, plannedBlocks = 24
    static let estimateMinutes = 5...720, blockMinutes = 5...720
}

/// Tool listing exposed through `tools/list`; descriptions are what the agent reads before calling.
enum MCPTools {
    static let readOnly: [String: Any] = ["readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
    static let proposes: [String: Any] = ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false]

    static var list: [[String: Any]] {
        let date: [String: Any] = ["type": "string", "pattern": "^\\d{4}-\\d{2}-\\d{2}$", "description": "Día local, AAAA-MM-DD."]
        let time: [String: Any] = ["type": "string", "pattern": "^([01]\\d|2[0-4]):[0-5]\\d$", "description": "Hora local, HH:mm."]
        let title: [String: Any] = ["type": "string", "minLength": 1, "maxLength": ToolLimits.titleCharacters]
        let id: [String: Any] = ["type": "string", "minLength": 1, "maxLength": ToolLimits.idCharacters]
        let summary: [String: Any] = ["type": "string", "maxLength": ToolLimits.summaryCharacters,
                                      "description": "Por qué propones esto, en una o dos frases para Ángel."]
        let estimate: [String: Any] = ["type": "integer", "minimum": ToolLimits.estimateMinutes.lowerBound,
                                       "maximum": ToolLimits.estimateMinutes.upperBound, "description": "Duración estimada en minutos."]
        func object(_ properties: [String: Any], _ required: [String]) -> [String: Any] {
            ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
        }
        let create = object(["action": ["const": "create"], "title": title, "due": date, "estimateMinutes": estimate,
                             "project": ["type": "string", "maxLength": ToolLimits.projectCharacters]], ["action", "title"])
        let move = object(["action": ["const": "move"], "taskId": id, "date": date, "time": time], ["action", "taskId", "date"])
        let postpone = object(["action": ["const": "postpone"], "taskId": id, "date": date], ["action", "taskId", "date"])
        let block = object(["title": title, "start": time, "end": time, "taskId": id], ["title", "start", "end"])
        return [
            ["name": "get_day", "title": "Leer el día",
             "description": "Devuelve un día de Deep Work: tareas (Todoist y Notion), bloques planificados, eventos de calendario, rutinas y sesiones realmente hechas. Solo lectura. Las horas van en ISO 8601 con desfase local. Los eventos y rutinas no se pueden cambiar con este servidor.",
             "inputSchema": object(["date": date.merging(["description": "Día local AAAA-MM-DD; si se omite, hoy."]) { $1 }], []),
             "annotations": readOnly],
            ["name": "propose_tasks", "title": "Proponer cambios de tareas",
             "description": "Propone crear, mover (a otro día y, opcionalmente, una hora) o aplazar tareas. No cambia nada: la propuesta aparece en Deep Work y Ángel la confirma o la descarta; nunca se escribe directamente en Todoist, Notion ni Google. No existe borrar, archivar ni completar. Usa los taskId que devuelve get_day.",
             "inputSchema": object(["summary": summary,
                                    "changes": ["type": "array", "minItems": 1, "maxItems": ToolLimits.taskChanges,
                                                "items": ["oneOf": [create, move, postpone]]]], ["changes"]),
             "annotations": proposes],
            ["name": "propose_plan", "title": "Proponer bloques del día",
             "description": "Propone bloques de trabajo nuevos para un día (de hoy en adelante), opcionalmente ligados a una tarea. No cambia nada: Ángel confirma la propuesta en Deep Work. Los bloques no pueden solaparse entre sí y duran de 5 min a 12 h. Consulta antes get_day para respetar eventos y rutinas.",
             "inputSchema": object(["date": date, "summary": summary,
                                    "blocks": ["type": "array", "minItems": 1, "maxItems": ToolLimits.plannedBlocks, "items": block]],
                                   ["date", "blocks"]),
             "annotations": proposes],
        ]
    }

    // MARK: Argument validation (mirrors the schemas above; unknown fields are rejected).

    static func dayArgument(_ arguments: [String: Any], today: MCPDate) throws -> MCPDate {
        try onlyKeys(arguments, ["date"], in: "argumentos")
        guard let value = arguments["date"] else { return today }
        return try date(value, "date")
    }

    static func taskChanges(_ arguments: [String: Any], today: MCPDate) throws -> (summary: String?, changes: [MCPTaskChange]) {
        try onlyKeys(arguments, ["summary", "changes"], in: "argumentos")
        guard let items = arguments["changes"] as? [Any], !items.isEmpty else { throw ToolInputError("changes debe ser una lista con al menos un cambio.") }
        guard items.count <= ToolLimits.taskChanges else { throw ToolInputError("Como máximo \(ToolLimits.taskChanges) cambios por propuesta.") }
        var touched = Set<String>()
        let changes = try items.enumerated().map { index, item -> MCPTaskChange in
            let place = "changes[\(index)]"
            guard let change = item as? [String: Any] else { throw ToolInputError("\(place) debe ser un objeto.") }
            let action = change["action"] as? String
            switch action {
            case "create":
                try onlyKeys(change, ["action", "title", "due", "estimateMinutes", "project"], in: place)
                let due = try change["due"].map { try date($0, place + ".due", notBefore: today) }
                let estimate = try change["estimateMinutes"].map { try integer($0, place + ".estimateMinutes", ToolLimits.estimateMinutes) }
                let project = try change["project"].map { try text($0, place + ".project", ToolLimits.projectCharacters) }
                return .create(title: try text(change["title"], place + ".title", ToolLimits.titleCharacters),
                               due: due, estimateMinutes: estimate, project: project)
            case "move", "postpone":
                try onlyKeys(change, action == "move" ? ["action", "taskId", "date", "time"] : ["action", "taskId", "date"], in: place)
                let task = try text(change["taskId"], place + ".taskId", ToolLimits.idCharacters)
                guard touched.insert(task).inserted else { throw ToolInputError("La tarea \(task) aparece más de una vez.") }
                let day = try date(change["date"], place + ".date", notBefore: today)
                if action == "postpone" { return .postpone(taskID: task, date: day) }
                return .move(taskID: task, date: day, time: try change["time"].map { try time($0, place + ".time", allowMidnightEnd: false) })
            default:
                throw ToolInputError("\(place).action debe ser create, move o postpone; no se puede borrar, archivar ni completar.")
            }
        }
        return (try summary(arguments), changes)
    }

    static func plan(_ arguments: [String: Any], today: MCPDate) throws -> (summary: String?, date: MCPDate, blocks: [MCPPlannedBlock]) {
        try onlyKeys(arguments, ["date", "summary", "blocks"], in: "argumentos")
        let day = try date(arguments["date"], "date", notBefore: today)
        guard let items = arguments["blocks"] as? [Any], !items.isEmpty else { throw ToolInputError("blocks debe ser una lista con al menos un bloque.") }
        guard items.count <= ToolLimits.plannedBlocks else { throw ToolInputError("Como máximo \(ToolLimits.plannedBlocks) bloques por día.") }
        let blocks = try items.enumerated().map { index, item -> MCPPlannedBlock in
            let place = "blocks[\(index)]"
            guard let block = item as? [String: Any] else { throw ToolInputError("\(place) debe ser un objeto.") }
            try onlyKeys(block, ["title", "start", "end", "taskId"], in: place)
            let start = try time(block["start"], place + ".start", allowMidnightEnd: false)
            let end = try time(block["end"], place + ".end", allowMidnightEnd: true)
            guard ToolLimits.blockMinutes.contains(end.minutes - start.minutes) else {
                throw ToolInputError("\(place) debe terminar después de empezar y durar entre 5 min y 12 h.")
            }
            return MCPPlannedBlock(title: try text(block["title"], place + ".title", ToolLimits.titleCharacters), start: start, end: end,
                                   taskID: try block["taskId"].map { try text($0, place + ".taskId", ToolLimits.idCharacters) })
        }
        let sorted = blocks.sorted { $0.start < $1.start }
        for (earlier, later) in zip(sorted, sorted.dropFirst()) where later.start < earlier.end {
            throw ToolInputError("Los bloques «\(earlier.title)» y «\(later.title)» se solapan.")
        }
        return (try summary(arguments), day, blocks)
    }

    private static func summary(_ arguments: [String: Any]) throws -> String? {
        try arguments["summary"].map { try text($0, "summary", ToolLimits.summaryCharacters, allowEmpty: true) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func onlyKeys(_ object: [String: Any], _ allowed: Set<String>, in place: String) throws {
        if let extra = object.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw ToolInputError("Campo no admitido en \(place): \(extra).")
        }
    }

    private static func text(_ value: Any?, _ name: String, _ limit: Int, allowEmpty: Bool = false) throws -> String {
        guard let raw = value as? String else { throw ToolInputError("\(name) debe ser texto.") }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowEmpty || !trimmed.isEmpty else { throw ToolInputError("\(name) no puede estar vacío.") }
        guard trimmed.count <= limit else { throw ToolInputError("\(name) admite como máximo \(limit) caracteres.") }
        guard !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw ToolInputError("\(name) no puede contener saltos de línea ni caracteres de control.")
        }
        return trimmed
    }

    private static func date(_ value: Any?, _ name: String, notBefore today: MCPDate? = nil) throws -> MCPDate {
        guard let raw = value as? String, let day = MCPDate(raw) else { throw ToolInputError("\(name) debe ser una fecha real AAAA-MM-DD.") }
        if let today, day < today { throw ToolInputError("\(name) (\(day)) ya ha pasado.") }
        return day
    }

    private static func time(_ value: Any?, _ name: String, allowMidnightEnd: Bool) throws -> MCPTime {
        guard let raw = value as? String, let time = MCPTime(raw), allowMidnightEnd || time.minutes < 1440 else {
            throw ToolInputError("\(name) debe ser una hora HH:mm.")
        }
        return time
    }

    private static func integer(_ value: Any, _ name: String, _ range: ClosedRange<Int>) throws -> Int {
        guard let number = JSONValue.integer(value), range.contains(number) else {
            throw ToolInputError("\(name) debe ser un entero entre \(range.lowerBound) y \(range.upperBound).")
        }
        return number
    }

    // MARK: Day output

    static func dayJSON(_ day: MCPDay, date: MCPDate, timeZone: TimeZone) -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        func stamp(_ value: Date) -> String { formatter.string(from: value) }
        func compact(_ values: [String: Any?]) -> [String: Any] { values.compactMapValues { $0 } }
        return [
            "date": date.description, "timeZone": timeZone.identifier,
            "tasks": day.tasks.map { compact(["id": $0.id, "title": $0.title, "source": $0.source, "project": $0.project,
                                              "due": $0.due?.description, "estimateMinutes": $0.estimateMinutes, "completed": $0.completed]) },
            "blocks": day.blocks.map { compact(["id": $0.id, "title": $0.title, "start": stamp($0.start), "end": stamp($0.end), "taskId": $0.taskID]) },
            "events": day.events.map { ["id": $0.id, "title": $0.title, "start": stamp($0.start), "end": stamp($0.end),
                                        "calendar": $0.calendar, "allDay": $0.allDay] as [String: Any] },
            "routines": day.routines.map { ["id": $0.id, "title": $0.title, "start": stamp($0.start), "end": stamp($0.end)] as [String: Any] },
            "sessions": day.sessions.map { compact(["id": $0.id, "title": $0.title, "start": stamp($0.start), "end": stamp($0.end),
                                                    "taskId": $0.taskID, "blockId": $0.blockID]) },
        ]
    }
}

enum JSONValue {
    static func isBool(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    /// Whole JSON numbers only; booleans and fractions are not integers.
    static func integer(_ value: Any) -> Int? {
        guard !isBool(value), let number = value as? NSNumber else { return nil }
        let double = number.doubleValue
        guard double.rounded() == double, abs(double) < 1e15 else { return nil }
        return Int(double)
    }

    static func data(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    }
}
