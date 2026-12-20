import Foundation
@testable import TasksAdapter
import TasksDomain

/// A `GET /v1/databases/{id}` answer as Notion gives it (2022-06-28): properties keyed by name, a status with groups.
private func database(_ properties: [String: [String: Any]], title: String = "Tareas", id: String = "0123abcd-0123-4567-89ab-0123456789ab") -> [String: Any] {
    var keyed: [String: Any] = [:]
    for (name, value) in properties { var property = value; property["name"] = name; property["id"] = String(name.prefix(4)); keyed[name] = property }
    return ["object": "database", "id": id, "title": [["type": "text", "plain_text": title]], "properties": keyed]
}
private func option(_ id: String, _ name: String) -> [String: Any] { ["id": id, "name": name, "color": "default"] }
private func select(_ names: [String], type: String = "select") -> [String: Any] {
    ["type": type, type: ["options": names.map { option($0, $0) }]]
}
private func status(_ groups: [(String, [String])]) -> [String: Any] {
    let options = groups.flatMap(\.1).map { option("id-" + $0, $0) }
    return ["type": "status", "status": ["options": options,
        "groups": groups.map { ["id": "g-" + $0.0, "name": $0.0, "color": "gray", "option_ids": $0.1.map { "id-" + $0 }] }]]
}
private let text: [String: Any] = ["type": "rich_text", "rich_text": [String: Any]()]
private let date: [String: Any] = ["type": "date", "date": [String: Any]()]

func notionSchemaChecks(_ checks: Checks) async throws {
    // Links and ids.
    let id = "0123abcd-0123-4567-89ab-0123456789ab"
    try checks.check("A notion.so link with a title gives the database id, not the view in ?v=",
        NotionDatabaseLink.id("https://www.notion.so/angel/Tareas-0123abcd0123456789ab0123456789ab?v=ffffffffffffffffffffffffffffffff&pvs=4") == id)
    try checks.check("A raw id reads with or without dashes, any case, with spaces around",
        NotionDatabaseLink.id("0123ABCD0123456789AB0123456789AB") == id && NotionDatabaseLink.id("  \(id)\n") == id)
    try checks.check("A bare id link and a notion.site link read too",
        NotionDatabaseLink.id("notion.so/0123abcd0123456789ab0123456789ab") == id
        && NotionDatabaseLink.id("https://angel.notion.site/0123abcd0123456789ab0123456789ab/") == id)
    try checks.check("Text that is not an id gives nothing",
        NotionDatabaseLink.id("") == nil && NotionDatabaseLink.id("https://www.notion.so/angel/Tareas") == nil
        && NotionDatabaseLink.id("hola0123abcd0123456789ab0123456789ab") == nil && NotionDatabaseLink.id("0123abcd0123456789ab0123456789zz") == nil)

    // Spanish board with a status property and its groups.
    let spanish = NotionSchema.infer(database([
        "Nombre": ["type": "title", "title": [String: Any]()],
        "Creada": ["type": "created_time", "created_time": [String: Any]()],
        "Entrega": date, "Fecha": date,
        "Estado": status([("Por hacer", ["Algún día", "Pendiente"]), ("En curso", ["En curso", "Esperando"]),
                          ("Completado", ["Cancelado", "Hecho"])]),
        "Prioridad": select(["P1", "P2", "P3", "P4"]),
        "Área": select(["Universidad", "Personal"], type: "multi_select"),
        "Deep Work id": text,
    ]))
    try checks.check("Spanish status board: title, «Fecha» before another date, status with its complete and to-do groups",
        spanish.name == "Tareas" && spanish.titleProperty == "Nombre" && spanish.dateProperty == "Fecha"
        && spanish.statusProperty == "Estado" && spanish.statusKind == .status && spanish.doneValue == "Hecho"
        && spanish.openValue == "Pendiente" && spanish.somedayValue == "Algún día" && spanish.waitingValue == "Esperando"
        && spanish.closedValues == ["Cancelado"])
    try checks.check("Spanish board: P1…P4 select is the priority, «Área» (multi-select) the project, nothing blocks",
        spanish.priorityProperty == "Prioridad" && spanish.projectProperty == "Área" && spanish.deepWorkIDProperty == "Deep Work id"
        && spanish.blockers.isEmpty && spanish.mapping?.databaseID == id && spanish.mapping?.closedValues == ["Cancelado"])
    try checks.check("The mapping reads in plain Spanish",
        spanish.summary.hasPrefix("Título: Nombre · Fecha: Fecha · Estado: Estado (Hecho / Pendiente) · Prioridad: Prioridad · Proyecto: Área"))

    // English board, status groups named as Notion names them, no date nor project, no «Deep Work id».
    let english = NotionSchema.infer(database([
        "Task name": ["type": "title", "title": [String: Any]()],
        "Status": status([("To-do", ["Not started"]), ("In progress", ["In progress"]), ("Complete", ["Done"])]),
        "Tags": select(["Work", "Home"]),
    ], title: "Tasks"))
    try checks.check("English board: status «Done» / «Not started», no date or project shown as —",
        english.titleProperty == "Task name" && english.doneValue == "Done" && english.openValue == "Not started"
        && english.dateProperty == nil && english.projectProperty == nil && english.priorityProperty == nil
        && english.summary == "Título: Task name · Fecha: — · Estado: Status (Done / Not started) · Prioridad: — · Proyecto: —")
    try checks.check("A board without «Deep Work id» says so and has no mapping until it is added",
        english.needsDeepWorkID && english.mapping == nil && english.blockers == ["Falta la propiedad «Deep Work id» (texto): Deep Work la usa al crear tareas."])

    // Select-kind status (older boards): «Status» select with names, the project is a relation named «Project».
    let selectKind = NotionSchema.infer(database([
        "Name": ["type": "title", "title": [String: Any]()],
        "Due": date,
        "Status": select(["Backlog", "To Do", "Doing", "Completed"]),
        "Priority": select(["p1", "p2", "p3"]),
        "Project": ["type": "relation", "relation": ["database_id": "x"]],
        "deep work ID": text,
    ]))
    try checks.check("Select status: kind select, «Completed» done, «To Do» open, relation project, «Due» date, case-free Deep Work id",
        selectKind.statusKind == .select && selectKind.statusProperty == "Status" && selectKind.doneValue == "Completed"
        && selectKind.openValue == "To Do" && selectKind.projectProperty == "Project" && selectKind.dateProperty == "Due"
        && selectKind.priorityProperty == "Priority" && selectKind.deepWorkIDProperty == "deep work ID"
        && selectKind.mapping?.statusKind == .select && selectKind.mapping?.deepWorkIDProperty == "deep work ID")

    // Blockers: no status at all; a status without recognisable values; a «Deep Work id» that is not text.
    let noStatus = NotionSchema.infer(database(["Nombre": ["type": "title", "title": [String: Any]()], "Deep Work id": text]))
    let odd = NotionSchema.infer(database([
        "Nombre": ["type": "title", "title": [String: Any]()],
        "Fase": status([("Otro", ["Uno", "Dos"])]),
        "Deep Work id": ["type": "number", "number": [String: Any]()],
    ]))
    try checks.check("No status property: a specific blocker and no mapping",
        noStatus.statusProperty == nil && noStatus.mapping == nil && noStatus.blockers.first?.contains("No hay propiedad de estado") == true)
    try checks.check("A status without done/open values and a non-text «Deep Work id» are named",
        odd.statusProperty == "Fase" && odd.doneValue == nil && odd.openValue == nil && odd.deepWorkIDWrongType && !odd.needsDeepWorkID
        && odd.blockers.count == 3 && odd.blockers[0].contains("valor de hecho") && odd.blockers[2].contains("no es de texto"))

    // The client: GET with the version header; PATCH adds the text property only when asked; errors in Spanish.
    let transport = StubTransport()
    var schema = database(["Name": ["type": "title", "title": [String: Any]()],
                           "Status": status([("To-do", ["Not started"]), ("Complete", ["Done"])])])
    transport.handler = { request in
        if request.httpMethod == "PATCH" {
            var properties = schema["properties"] as! [String: Any]
            properties["Deep Work id"] = ["id": "dw", "name": "Deep Work id", "type": "rich_text", "rich_text": [String: Any]()]
            schema["properties"] = properties
        }
        return Reply(json: schema)
    }
    let client = NotionSetupClient(token: "secret_x", transport: transport)
    let before = try await client.database(id)
    try checks.check("Comprobar sends one GET databases/{id} with the token and Notion-Version",
        transport.requests.count == 1 && transport.requests[0].httpMethod == "GET" && transport.requests[0].path == "/v1/databases/\(id)"
        && transport.requests[0].value(forHTTPHeaderField: "Notion-Version") == NotionSource.version
        && transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer secret_x" && before.needsDeepWorkID)
    let after = try await client.addDeepWorkID(id)
    let added = (transport.requests[1].json["properties"] as? [String: Any])?["Deep Work id"] as? [String: Any]
    try checks.check("Creating «Deep Work id» PATCHes the database with an empty rich_text property and reads the new schema",
        transport.requests[1].httpMethod == "PATCH" && added?["rich_text"] != nil && added?.count == 1
        && after.deepWorkIDProperty == "Deep Work id" && after.mapping != nil)
    func failure(_ status: Int, _ body: [String: Any] = [:], lost: Bool = false) async -> NotionSetupError? {
        let failing = StubTransport(); failing.handler = { _ in Reply(status: status, json: body, lost: lost) }
        do { _ = try await NotionSetupClient(token: "t", transport: failing).database(id); return nil }
        catch { return error as? NotionSetupError }
    }
    let unauthorized = await failure(401), notShared = await failure(404), forbidden = await failure(403)
    let page = await failure(400, ["message": "Provided ID \(id) is a page, not a database."])
    let busy = await failure(503), offline = await failure(200, lost: true)
    try checks.check("401 is a rejected token, 404/403 a base not shared with the integration, 400 on a page says so",
        unauthorized == .unauthorized && notShared == .notShared && forbidden == .notShared && page == .notADatabase
        && NotionSetupError.notShared.message.contains("Comparte la base con la integración"))
    try checks.check("5xx asks to retry later and a lost answer is a network error, both in Spanish",
        busy == .unavailable(503) && offline == .network && NotionSetupError.network.message.hasPrefix("Sin conexión con Notion"))
}
