import Foundation

/// A Notion database link or id as Ángel pastes it in Ajustes: a notion.so / notion.site URL (the id is the 32 hex
/// characters at the end of its last path part; `?v=` is the view, not the database) or the raw id, with or without
/// dashes. Returns the id in its dashed, lowercased form; nil when there is no id.
public enum NotionDatabaseLink {
    public static func id(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cut = value.firstIndex(where: { $0 == "?" || $0 == "#" }) { value = String(value[..<cut]) }
        while value.hasSuffix("/") { value.removeLast() }
        if let slash = value.lastIndex(of: "/") { value = String(value[value.index(after: slash)...]) }
        let compact = value.replacingOccurrences(of: "-", with: "").lowercased()
        guard compact.count >= 32 else { return nil }
        let hex = String(compact.suffix(32))
        guard hex.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        // A bare id must be only the id: «hola0123…» is not a link.
        if !text.contains("/"), compact.count != 32 { return nil }
        let parts = [8, 4, 4, 4, 12]
        var index = hex.startIndex, groups: [String] = []
        for length in parts {
            let end = hex.index(index, offsetBy: length); groups.append(String(hex[index..<end])); index = end
        }
        return groups.joined(separator: "-")
    }
}

/// What a Notion database's schema (`GET /v1/databases/{id}`) says about mapping it to tasks: the properties Deep Work
/// reads, the done/open values of its status, and what blocks connecting it. Read only; nothing is guessed from pages.
public struct NotionSchemaInference: Equatable {
    public var databaseID: String
    /// The database's own title («Tareas»), empty when it has none.
    public var name: String
    public var titleProperty: String?
    public var dateProperty: String?
    public var statusProperty: String?
    public var statusKind: NotionStatusKind = .status
    public var doneValue: String?
    public var openValue: String?
    public var somedayValue: String?
    public var waitingValue: String?
    public var closedValues: [String] = []
    public var priorityProperty: String?
    public var projectProperty: String?
    /// The rich text property creates write their operation id to; nil when the database has none.
    public var deepWorkIDProperty: String?
    /// A property named «Deep Work id» that is not text: Notion cannot add the right one beside it.
    public var deepWorkIDWrongType = false

    /// Problems that keep the database from being connected, in Spanish, in the order to fix them.
    public var blockers: [String] {
        var list: [String] = []
        if titleProperty == nil { list.append("La base no tiene propiedad de título.") }
        if let status = statusProperty {
            if doneValue == nil { list.append("No encuentro en «\(status)» el valor de hecho (una opción del grupo Completado, o «Hecho» / «Done»).") }
            if openValue == nil { list.append("No encuentro en «\(status)» el valor de pendiente (una opción del grupo Por hacer, o «Por hacer» / «Not started»).") }
        } else {
            list.append("No hay propiedad de estado: añade una de tipo Estado, o una selección llamada «Estado».")
        }
        if deepWorkIDWrongType {
            list.append("La propiedad «\(NotionSchema.deepWorkID)» existe pero no es de texto: cámbiala a Texto en Notion.")
        } else if deepWorkIDProperty == nil {
            list.append("Falta la propiedad «\(NotionSchema.deepWorkID)» (texto): Deep Work la usa al crear tareas.")
        }
        return list
    }
    /// The only blocker is the missing «Deep Work id», which Deep Work can add on request.
    public var needsDeepWorkID: Bool { deepWorkIDProperty == nil && !deepWorkIDWrongType }

    /// The mapping to save; nil while anything blocks it.
    public var mapping: NotionDatabaseMapping? {
        guard blockers.isEmpty, let title = titleProperty, let status = statusProperty, let done = doneValue, let open = openValue,
              let deepWorkID = deepWorkIDProperty else { return nil }
        var mapping = NotionDatabaseMapping(databaseID: databaseID, titleProperty: title, dateProperty: dateProperty, statusProperty: status,
            statusKind: statusKind, doneValue: done, openValue: open, somedayValue: somedayValue, waitingValue: waitingValue,
            projectProperty: projectProperty, deepWorkIDProperty: deepWorkID, priorityProperty: priorityProperty)
        mapping.closedValues = closedValues.isEmpty ? nil : closedValues
        return mapping
    }

    /// «Título: Nombre · Fecha: Fecha · Estado: Estado (Hecho / Por hacer) · Prioridad: Prioridad · Proyecto: —».
    public var summary: String {
        let dash = "—"
        var status = statusProperty ?? dash
        if statusProperty != nil { status += " (\(doneValue ?? "?") / \(openValue ?? "?"))" }
        var parts = ["Título: \(titleProperty ?? dash)", "Fecha: \(dateProperty ?? dash)", "Estado: \(status)",
                     "Prioridad: \(priorityProperty ?? dash)", "Proyecto: \(projectProperty ?? dash)"]
        if let somedayValue { parts.append("Algún día: \(somedayValue)") }
        if let waitingValue { parts.append("En espera: \(waitingValue)") }
        if !closedValues.isEmpty { parts.append("Se ocultan: \(closedValues.joined(separator: ", "))") }
        return parts.joined(separator: " · ")
    }
}

public enum NotionSchema {
    public static let deepWorkID = "Deep Work id"

    /// Reads a `GET /v1/databases/{id}` answer. Properties are visited by name, so the result does not depend on the
    /// order the JSON came in; names compare without case or accents.
    public static func infer(_ database: [String: Any]) -> NotionSchemaInference {
        let id = database["id"] as? String ?? ""
        let name = (database["title"] as? [[String: Any]] ?? []).compactMap { $0["plain_text"] as? String }.joined()
        var result = NotionSchemaInference(databaseID: id, name: name)
        let properties = (database["properties"] as? [String: [String: Any]] ?? [:])
            .map { (name: ($0.value["name"] as? String) ?? $0.key, type: $0.value["type"] as? String ?? "", value: $0.value) }
            .sorted { $0.name < $1.name }
        func of(_ type: String) -> [(name: String, type: String, value: [String: Any])] { properties.filter { $0.type == type } }
        func named(_ list: [(name: String, type: String, value: [String: Any])], _ names: [String]) -> (name: String, type: String, value: [String: Any])? {
            for wanted in names { if let found = list.first(where: { key($0.name) == wanted }) { return found } }
            return nil
        }

        result.titleProperty = of("title").first?.name

        let dates = of("date")
        result.dateProperty = (named(dates, dateNames) ?? dates.first { candidate in dateHints.contains { key(candidate.name).contains($0) } } ?? dates.first)?.name

        // Status: a Notion status property (the one named «Estado»/«Status» first), else a select with such a name.
        let statuses = of("status")
        if let status = named(statuses, statusNames) ?? statuses.first {
            result.statusProperty = status.name; result.statusKind = .status
            let content = status.value["status"] as? [String: Any] ?? [:]
            let options = (content["options"] as? [[String: Any]] ?? []).compactMap { option -> (id: String, name: String)? in
                guard let name = option["name"] as? String else { return nil }
                return (option["id"] as? String ?? name, name)
            }
            let groups = content["groups"] as? [[String: Any]] ?? []
            func group(_ names: [String]) -> [String] {
                guard let group = groups.first(where: { names.contains(key($0["name"] as? String ?? "")) }) else { return [] }
                let ids = group["option_ids"] as? [String] ?? []
                return ids.compactMap { id in options.first { $0.id == id }?.name }
            }
            let complete = group(completeGroups), todo = group(todoGroups)
            let all = options.map(\.name)
            result.closedValues = complete.filter { closedNames.contains(key($0)) }
            result.somedayValue = pick(all, somedayNames); result.waitingValue = pick(all, waitingNames)
            let parked = [result.somedayValue, result.waitingValue].compactMap { $0 }
            result.doneValue = pick(complete.filter { !result.closedValues.contains($0) }, doneNames)
                ?? complete.first { !result.closedValues.contains($0) } ?? pick(all, doneNames)
            // The «Por hacer» group's first option, unless it is a someday/waiting one; a known name in it wins.
            result.openValue = pick(todo, openNames) ?? todo.first { !parked.contains($0) } ?? pick(all, openNames)
        } else if let select = named(of("select"), statusNames) {
            result.statusProperty = select.name; result.statusKind = .select
            let all = options(select.value, "select")
            result.doneValue = pick(all, doneNames); result.openValue = pick(all, openNames)
            result.closedValues = all.filter { closedNames.contains(key($0)) }
            result.somedayValue = pick(all, somedayNames); result.waitingValue = pick(all, waitingNames)
        }

        // Priority: a select whose options are «P1»…«P4» (NotionSource reads the number after the P).
        let priorities = of("select").filter { candidate in
            options(candidate.value, "select").filter { priorityPattern($0) }.count >= 2 && candidate.name != result.statusProperty
        }
        result.priorityProperty = (named(priorities, priorityNames) ?? priorities.first)?.name

        let projects = properties.filter { ["select", "multi_select", "relation"].contains($0.type) && $0.name != result.statusProperty
            && $0.name != result.priorityProperty }
        result.projectProperty = named(projects, projectNames)?.name

        if let own = properties.first(where: { key($0.name) == key(deepWorkID) }) {
            if own.type == "rich_text" { result.deepWorkIDProperty = own.name } else { result.deepWorkIDWrongType = true }
        }
        return result
    }

    static let dateNames = ["fecha", "date", "due", "due date", "fecha limite", "vencimiento", "deadline", "fecha de entrega", "cuando", "when"]
    static let dateHints = ["fecha", "date", "due"]
    static let statusNames = ["estado", "status", "state"]
    static let completeGroups = ["complete", "completed", "completado", "completada", "hecho", "done", "terminado"]
    static let todoGroups = ["to-do", "to do", "todo", "por hacer", "pendiente", "sin empezar", "not started"]
    static let doneNames = ["hecho", "hecha", "done", "completado", "completada", "completed", "complete", "terminado", "terminada", "finished"]
    static let openNames = ["por hacer", "not started", "sin empezar", "pendiente", "to do", "to-do", "todo", "sin iniciar"]
    static let closedNames = ["cancelado", "cancelada", "cancelled", "canceled", "descartado", "descartada", "archivado", "won't do"]
    static let somedayNames = ["algun dia", "someday", "quizas", "maybe"]
    static let waitingNames = ["esperando", "en espera", "waiting", "bloqueado", "blocked"]
    static let priorityNames = ["prioridad", "priority", "prio"]
    static let projectNames = ["proyecto", "project", "area", "proyectos", "projects", "areas"]

    static func options(_ property: [String: Any], _ type: String) -> [String] {
        ((property[type] as? [String: Any])?["options"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
    }
    static func pick(_ values: [String], _ names: [String]) -> String? {
        for wanted in names { if let found = values.first(where: { key($0) == wanted }) { return found } }
        return nil
    }
    static func priorityPattern(_ value: String) -> Bool {
        let upper = value.uppercased()
        return upper.count == 2 && upper.hasPrefix("P") && ("1"..."4").contains(String(upper.last!))
    }
    /// Case and accents do not matter: «Área» is «area», «Algún día» is «algun dia».
    static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }
}

/// Why checking a database in Ajustes failed, with the sentence Ajustes shows.
public enum NotionSetupError: Error, Equatable {
    case unauthorized
    case notShared
    case notADatabase
    case unavailable(Int)
    case network
    case other(String)

    public var message: String {
        switch self {
        case .unauthorized: return "Notion rechazó el token. Copia de nuevo el secreto de la integración (notion.so/my-integrations)."
        case .notShared: return "Notion no deja ver esa base con este token. Comparte la base con la integración en Notion (••• › Conexiones)."
        case .notADatabase: return "Ese enlace no es de una base de datos de Notion. Abre la base como página completa y copia su enlace."
        case let .unavailable(status): return "Notion no responde ahora (\(status)). Prueba de nuevo en un momento."
        case .network: return "Sin conexión con Notion. Revisa la red y vuelve a pulsar «Comprobar»."
        case let .other(text): return "Notion no aceptó la petición: \(text)"
        }
    }
}

/// The two requests Ajustes makes while connecting a database: read its schema and, only when Ángel asks, add the
/// «Deep Work id» text property. Same version header as `NotionSource`.
public struct NotionSetupClient {
    let token: String
    let transport: TaskTransport
    let base = URL(string: "https://api.notion.com/v1/")!

    public init(token: String, transport: TaskTransport) { self.token = token; self.transport = transport }

    public func database(_ id: String) async throws -> NotionSchemaInference {
        NotionSchema.infer(try await send("databases/\(id)", "GET", nil))
    }

    /// PATCHes the database to add a rich text «Deep Work id»; answers the schema as it is after the change.
    public func addDeepWorkID(_ id: String) async throws -> NotionSchemaInference {
        NotionSchema.infer(try await send("databases/\(id)", "PATCH", ["properties": [NotionSchema.deepWorkID: ["rich_text": [String: Any]()]]]))
    }

    func send(_ path: String, _ method: String, _ body: [String: Any]?) async throws -> [String: Any] {
        let request = HTTP.request(base.appendingPathComponent(path), method: method, token: token,
            headers: ["Notion-Version": NotionSource.version, "Content-Type": "application/json"], body: body.map(HTTP.body))
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(request) } catch { throw NotionSetupError.network }
        switch response.statusCode {
        case 200..<300:
            guard let object = try? HTTP.json(data) else { throw NotionSetupError.other("respuesta inesperada") }
            return object
        case 401: throw NotionSetupError.unauthorized
        case 403, 404: throw NotionSetupError.notShared
        case 400:
            let text = HTTP.message(data)
            if text.lowercased().contains("not a database") || text.lowercased().contains("is a page") { throw NotionSetupError.notADatabase }
            throw NotionSetupError.other(text)
        case 429, 500...: throw NotionSetupError.unavailable(response.statusCode)
        default: throw NotionSetupError.other(HTTP.message(data))
        }
    }
}
