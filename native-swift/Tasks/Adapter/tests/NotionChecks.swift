import Foundation
@testable import TasksAdapter
import TasksDomain

private func page(_ id: String, title: String, status: String, date: String? = nil, edited: String, creator: String = "user",
                  created: String = "2026-11-08T09:00:00.000Z", deepWorkID: String? = nil, people: [[String: Any]]? = nil) -> [String: Any] {
    var properties: [String: Any] = [
        "Nombre": ["type": "title", "title": [["plain_text": title]]],
        "Estado": ["type": "status", "status": ["name": status]],
        "Minutos": ["type": "number", "number": 45],
        "Área": ["type": "select", "select": ["name": "Universidad"]],
        "Prioridad": ["type": "select", "select": title == "Ensayo" ? ["name": "P2"] as Any : NSNull()],
    ]
    if let date { properties["Fecha"] = ["type": "date", "date": ["start": date]] }
    if let people { properties["Persona"] = ["type": "people", "people": people] }
    if let deepWorkID { properties["Deep Work id"] = ["type": "rich_text", "rich_text": [["plain_text": deepWorkID]]] }
    return ["id": id, "object": "page", "last_edited_time": edited, "created_time": created, "created_by": ["id": creator],
            "archived": false, "url": "https://www.notion.so/\(id)", "properties": properties]
}

func notionChecks(_ checks: Checks, _ root: URL) async throws {
    let mapping = NotionDatabaseMapping(databaseID: "db-1", titleProperty: "Nombre", dateProperty: "Fecha", statusProperty: "Estado",
                                        doneValue: "Hecho", openValue: "Pendiente", somedayValue: "Algún día", waitingValue: "Esperando",
                                        estimateProperty: "Minutos", projectProperty: "Área", priorityProperty: "Prioridad")
    let transport = StubTransport()
    var queryReplies: [[[String: Any]]] = [
        [page("p1", title: "Ensayo", status: "Pendiente", date: "2026-11-08T15:00:00.000+01:00", edited: "2026-11-08T09:10:00.000Z"),
         page("p2", title: "Idea", status: "Algún día", edited: "2026-11-08T09:20:00.000Z")],
        [page("p1", title: "Ensayo final", status: "Hecho", date: "2026-11-08", edited: "2026-11-08T09:30:00.000Z")],
    ]
    transport.handler = { request in
        guard request.path.hasSuffix("/query") else { return Reply(status: 404) }
        return Reply(json: ["results": queryReplies.removeFirst(), "has_more": false])
    }
    let source = NotionSource(workspace: "personal", token: "secret", databases: [mapping], transport: transport)
    let first = try await source.pull(cursor: nil)
    let essay = first.items.first { $0.originID == "p1" }!
    try checks.check("Notion full read maps title, status, date with time, estimate and select project",
                     first.replacesAll && essay.title == "Ensayo" && !essay.completed && essay.due == TaskDue(date: "2026-11-08", time: "15:00")
                     && essay.estimateMinutes == 45 && essay.project == "Universidad" && essay.version == "2026-11-08T09:10:00.000Z"
                     && essay.origin == .notion(workspace: "personal", database: "db-1"))
    try checks.check("Configured someday status surfaces as the bucket label", first.items.first { $0.originID == "p2" }!.labels == [TaskLabels.someday])
    try checks.check("«Prioridad» P2 reads as 2; an empty one as 4", essay.priority == 2 && first.items.first { $0.originID == "p2" }!.priority == 4)
    try checks.check("A priority is written as the select «P1»…«P4»",
                     ((try? source.properties(.setPriority(1), mapping))?["Prioridad"] as? [String: Any])
                        .flatMap { ($0["select"] as? [String: Any])?["name"] as? String } == "P1")
    try checks.check("Another project is the board's own property, and none leaves it empty",
                     (((try? source.properties(.move(to: essay.origin, place: "Trabajo"), mapping))?["Área"] as? [String: Any])?["select"] as? [String: Any])?["name"] as? String == "Trabajo"
                     && ((try? source.properties(.move(to: essay.origin, place: ""), mapping))?["Área"] as? [String: Any])?["select"] is NSNull)
    let bodyTransport = StubTransport(), long = String(repeating: "a", count: 2500)
    bodyTransport.handler = { _ in Reply(json: ["id": "made"]) }
    let mover = NotionSource(workspace: "personal", token: "secret", databases: [mapping], transport: bodyTransport)
    mover.linkColumns["db-1"] = "Enlace"
    _ = try await mover.apply(TaskSourceWrite(operationID: "op", change: .create(title: "Con notas", due: nil, origin: essay.origin, parent: nil, place: "Trabajo", link: "https://a.es\n" + long), origin: essay.origin, originID: nil, localID: "op"))
    let sentBody = bodyTransport.requests.last!.json, blocks = sentBody["children"] as? [[String: Any]] ?? []
    let texts = blocks.map { (($0["paragraph"] as? [String: Any])?["rich_text"] as? [[String: Any]] ?? []).compactMap { ($0["text"] as? [String: Any])?["content"] as? String } }
    try checks.check("The notes a task comes with are its page's text, whole and in pieces Notion takes, not its link column",
                     texts.map { $0.joined() } == ["https://a.es", long] && texts.joined().allSatisfy { $0.count <= 2000 } && (sentBody["properties"] as? [String: Any])?["Enlace"] == nil)
    var dateless = mapping; dateless.databaseID = "db-2"; dateless.dateProperty = nil; dateless.estimateProperty = nil
    let boards = NotionSource(workspace: "personal", token: "secret", databases: [mapping, dateless], transport: transport)
    let dated = TaskOrigin.notion(workspace: "personal", database: "db-1"), undated = TaskOrigin.notion(workspace: "personal", database: "db-2")
    try checks.check("A board without a date property says it keeps no dates, before anything is written",
                     boards.keepsDates(dated) && !boards.keepsDates(undated)
                     && (try? boards.properties(.setDue(TaskDue(date: "2026-11-09")), dateless)) == nil)
    try checks.check("Notion requests carry the documented version header and no filter on a full read",
                     transport.requests[0].value(forHTTPHeaderField: "Notion-Version") == "2022-06-28" && transport.requests[0].json["filter"] == nil)
    try checks.check("A database removed from organizer.json still belongs to its workspace, so a full read drops its tasks",
                     source.handles(.notion(workspace: "personal", database: "old-board")) && !source.handles(.notion(workspace: "tienda", database: "db-1")))
    let second = try await source.pull(cursor: first.cursor)
    let filter = transport.requests[1].json["filter"] as? [String: Any]
    try checks.check("Incremental read filters by last_edited_time from the cursor",
                     filter?["timestamp"] as? String == "last_edited_time"
                     && (filter?["last_edited_time"] as? [String: Any])?["on_or_after"] as? String == "2026-11-08T09:20:00.000Z"
                     && second.items.map(\.title) == ["Ensayo final"] && second.items[0].completed && !second.replacesAll)

    // A shared board read for one person: theirs (by name, any case or accent, or by id) and the unassigned
    // tasks Deep Work created; the other unassigned come apart, someone else's stay out, and the cursor still moves.
    var owned = mapping; owned.assigneeProperty = "Persona"; owned.assignee = "oscar roman"
    let shared = StubTransport()
    shared.handler = { _ in Reply(json: ["results": [
        page("m1", title: "Mía", status: "Pendiente", edited: "2026-11-08T10:00:00.000Z", people: [["object": "user", "id": "u-1", "name": "Óscar Román"]]),
        page("m2", title: "De los dos", status: "Pendiente", edited: "2026-11-08T10:01:00.000Z",
             people: [["object": "user", "id": "u-2", "name": "Hugo"], ["object": "user", "id": "u-1", "name": "Óscar Román"]]),
        page("o1", title: "De Hugo", status: "Pendiente", edited: "2026-11-08T10:02:00.000Z", people: [["object": "user", "id": "u-2", "name": "Hugo"]]),
        page("o2", title: "Sin nadie", status: "Pendiente", edited: "2026-11-08T10:03:00.000Z", people: []),
        page("d1", title: "Creada aquí", status: "Pendiente", edited: "2026-11-08T10:04:00.000Z", deepWorkID: "op-1", people: []),
        page("o3", title: "Última de Hugo", status: "Pendiente", edited: "2026-11-08T10:05:00.000Z", people: [["object": "user", "id": "u-2"]]),
    ], "has_more": false]) }
    let mine = try await NotionSource(workspace: "bazar", token: "secret", databases: [owned], transport: shared).pull(cursor: nil)
    let cursor = try JSONDecoder().decode([String: String].self, from: Data(mine.cursor.utf8))
    var byID = owned; byID.assignee = "u-1"
    let mineByID = try await NotionSource(workspace: "bazar", token: "secret", databases: [byID], transport: shared).pull(cursor: nil)
    try checks.check("A board with an assignee shows only that person's tasks and the unassigned ones Deep Work created",
                     mine.items.filter { $0.claim == nil }.map(\.originID) == ["m1", "m2", "d1"] && mineByID.items.filter { $0.claim == nil }.map(\.originID) == ["m1", "m2", "d1"]
                     && mine.items.filter { $0.claim != nil }.map(\.originID) == ["o2"] && mine.items.first { $0.originID == "o2" }?.claim == .free
                     && mine.removed == ["o1", "o3"]
                     && cursor["db-1"] == "2026-11-08T10:05:00.000Z")

    try await claimChecks(checks, root, owned)

    // A board with closed statuses (e.g. «Cancelado»): those pages are not read, the others are, and the cursor still moves.
    var withClosed = mapping; withClosed.closedValues = ["Cancelado"]
    let closedBoard = StubTransport()
    closedBoard.handler = { _ in Reply(json: ["results": [
        page("k1", title: "Abierta", status: "Pendiente", edited: "2026-11-08T12:00:00.000Z"),
        page("k2", title: "Cancelada", status: "Cancelado", edited: "2026-11-08T12:01:00.000Z"),
    ], "has_more": false]) }
    let closedPull = try await NotionSource(workspace: "bazar", token: "secret", databases: [withClosed], transport: closedBoard).pull(cursor: nil)
    let closedCursor = try JSONDecoder().decode([String: String].self, from: Data(closedPull.cursor.utf8))
    try checks.check("A board with closed statuses leaves those tasks out",
                     closedPull.items.map(\.originID) == ["k1"] && closedCursor["db-1"] == "2026-11-08T12:01:00.000Z")

    // A workspace taken out of organizer.json: its cached tasks leave at the next refresh, the others stay,
    // and nothing is sent for it.
    let store = TaskStore(directory: root.appendingPathComponent("retired-\(UUID().uuidString)"))
    _ = await TaskSyncEngine(store: store, sources: [NotionSource(workspace: "bazar", token: "secret", databases: [owned], transport: shared)]).refresh()
    let kept = StubTransport()
    kept.handler = { _ in Reply(json: ["results": [page("c1", title: "De Tienda", status: "Pendiente", edited: "2026-11-08T11:00:00.000Z")],
                                       "has_more": false]) }
    let retired = RetiredNotionSource(active: ["tienda"])
    let before = store.items.count
    await TaskSyncEngine(store: store, sources: [NotionSource(workspace: "tienda", token: "secret", databases: [mapping], transport: kept), retired]).refresh()
    let bazar = TaskOrigin.notion(workspace: "bazar", database: "db-1")
    let refused = (try? await retired.apply(TaskSourceWrite(operationID: "op-9", change: .complete, origin: bazar, originID: "m1", localID: "x"))) == nil
    try checks.check("Tasks of a Notion workspace removed from organizer.json leave at the next refresh; the configured ones stay",
                     before == 4 && store.items.map(\.originID) == ["c1"] && retired.handles(bazar) && !retired.handles(.todoist)
                     && !retired.handles(.notion(workspace: "tienda", database: "db-1")) && refused && shared.requests.count == 3)

    // Writes: status values, date with time zone; create with «Deep Work id».
    transport.requests = []
    transport.handler = { _ in Reply(json: ["id": "p1"]) }
    _ = try await source.apply(TaskSourceWrite(operationID: "op", change: .setLabel(TaskLabels.waiting, add: true), origin: essay.origin, originID: "p1", localID: "l"))
    _ = try await source.apply(TaskSourceWrite(operationID: "op", change: .setDue(TaskDue(date: "2026-11-09", time: "10:30")), origin: essay.origin, originID: "p1", localID: "l"))
    let status = ((transport.requests[0].json["properties"] as? [String: Any])?["Estado"] as? [String: Any])?["status"] as? [String: Any]
    let date = ((transport.requests[1].json["properties"] as? [String: Any])?["Fecha"] as? [String: Any])?["date"] as? [String: Any]
    try checks.check("Waiting label writes the configured status; due writes date, time and zone",
                     transport.requests[0].httpMethod == "PATCH" && status?["name"] as? String == "Esperando"
                     && date?["start"] as? String == "2026-11-09T10:30:00" && date?["time_zone"] != nil)

    // Create answered with a non-2xx: uncertain, a single POST, never retried by the engine.
    var posts = 0
    transport.handler = { request in
        if request.httpMethod == "POST", request.path == "/v1/pages" { posts += 1; return Reply(status: 502, json: ["message": "Bad gateway"]) }
        return Reply(status: 404)
    }
    let tasks = try engine(root, "notion", [source])
    let create = TaskWrite(.create(title: "Nueva", due: TaskDue(date: "2026-11-09"), origin: essay.origin, parent: nil))
    let result = await tasks.confirm(units: [TaskWriteUnit(title: "Crear", writes: [create])])
    await tasks.resume()
    let body = transport.requests.last { $0.path == "/v1/pages" }!.json
    let marker = ((body["properties"] as? [String: Any])?["Deep Work id"] as? [String: Any])?["rich_text"] as? [[String: Any]]
    try checks.check("Notion create non-2xx is uncertain and never retried automatically",
                     result[0].status == .uncertain && posts == 1 && (marker?.first?["text"] as? [String: Any])?["content"] as? String == create.operationID
                     && (body["parent"] as? [String: Any])?["database_id"] as? String == "db-1")
    // Neither of these got to be looked at: they are sent again, instead of left in doubt.
    let again = TaskSourceWrite(operationID: "y", change: create.change, origin: essay.origin, originID: nil, localID: "y")
    for (name, answer) in [("429", { _ in Reply(status: 429, headers: ["Retry-After": "3"]) }), ("sin red", { _ in throw TaskSourceError.unsent("-1009") })] as [(String, (URLRequest) throws -> Reply)] {
        transport.handler = answer
        var thrown: TaskSourceError?
        do { _ = try await source.apply(again) } catch { thrown = error as? TaskSourceError }
        try checks.check("A Notion create that was not taken is not in doubt (\(name))", thrown == (name == "429" ? TaskSourceError.retryable(status: 429, retryAfter: 3) : TaskSourceError.unsent("-1009")))
    }
    transport.handler = { _ in Reply(status: 400, json: ["message": "Estado is not a property that exists."]) }
    do { _ = try await source.apply(TaskSourceWrite(operationID: "x", change: create.change, origin: essay.origin, originID: nil, localID: "x")); try checks.check("400 must throw", false) }
    catch { try checks.check("A clear validation error on create is a rejection, not uncertain", { if case .rejected(400, _)? = error as? TaskSourceError { true } else { false } }()) }
    transport.handler = { _ in Reply(json: ["id": "page-new"]) }
    let placed = TaskChange.create(title: "Con producto", due: nil, origin: essay.origin, parent: nil, place: "Estudio")
    let placedID = try await source.apply(TaskSourceWrite(operationID: "p", change: placed, origin: essay.origin, originID: nil, localID: "p"))
    let placedBody = transport.requests.last { $0.path == "/v1/pages" }!.json
    let area = ((placedBody["properties"] as? [String: Any])?["Área"] as? [String: Any])?["select"] as? [String: Any]
    try checks.check("A create with a place writes it as the project select", placedID == "page-new" && area?["name"] as? String == "Estudio")

    // The link: the page's text on any board; its own column only if the board has one named so.
    let withLink = TaskChange.create(title: "Leer", due: nil, origin: essay.origin, parent: nil, link: "https://a.es/b")
    _ = try await source.apply(TaskSourceWrite(operationID: "l", change: withLink, origin: essay.origin, originID: nil, localID: "l"))
    let inText = transport.requests.last { $0.path == "/v1/pages" }!.json
    let paragraph = ((inText["children"] as? [[String: Any]])?.first?["paragraph"] as? [String: Any])?["rich_text"] as? [[String: Any]]
    source.linkColumns["db-1"] = "Enlace"
    _ = try await source.apply(TaskSourceWrite(operationID: "l2", change: withLink, origin: essay.origin, originID: nil, localID: "l2"))
    let inColumn = transport.requests.last { $0.path == "/v1/pages" }!.json, column = (inColumn["properties"] as? [String: Any])?["Enlace"] as? [String: Any]
    try checks.check("Notion keeps the link in the page, or in «Enlace» when the board has it; it never makes a column",
                     (paragraph?.first?["text"] as? [String: Any])?["content"] as? String == "https://a.es/b" && (inText["properties"] as? [String: Any])?["Enlace"] == nil
                     && column?["url"] as? String == "https://a.es/b" && inColumn["children"] == nil)
    source.linkColumns = [:]

    // Lookup by «Deep Work id» trusts only this integration's pages inside the window.
    transport.handler = { request in
        if request.path == "/v1/users/me" { return Reply(json: ["id": "bot", "type": "bot"]) }
        return Reply(json: ["has_more": false, "results": [
            page("copy", title: "Nueva", status: "Pendiente", edited: "2026-11-08T10:05:00.000Z", creator: "user", created: "2026-11-08T10:05:00.000Z", deepWorkID: "op-1"),
            page("old", title: "Nueva", status: "Pendiente", edited: "2026-11-08T08:00:00.000Z", creator: "bot", created: "2026-11-08T08:00:00.000Z", deepWorkID: "op-1"),
            page("mine", title: "Nueva", status: "Pendiente", edited: "2026-11-08T10:01:00.000Z", creator: "bot", created: "2026-11-08T10:01:00.000Z", deepWorkID: "op-1"),
        ]])
    }
    let found = try await source.find(operationID: "op-1", origin: essay.origin, since: ISO8601DateFormatter().date(from: "2026-11-08T10:00:00Z")!)
    let lookup = transport.requests.last { $0.path.hasSuffix("/query") }!.json["filter"] as? [String: Any]
    try checks.check("Uncertain create is confirmed only by a page this integration created in the window",
                     found?.originID == "mine" && lookup?["property"] as? String == "Deep Work id")

    // The page body is the description, read on demand: one request, text blocks only, nil for an empty body.
    func block(_ type: String, _ text: String, checked: Bool? = nil) -> [String: Any] {
        var content: [String: Any] = ["rich_text": [["plain_text": text]]]
        if let checked { content["checked"] = checked }
        return ["type": type, type: content]
    }
    var bodies: [String: [[String: Any]]] = [
        "p1": [block("heading_2", "Objetivo"), block("paragraph", "Leer el capítulo 3"), ["type": "image", "image": ["type": "external"]],
               block("numbered_list_item", "Resumen"), block("numbered_list_item", "Esquema"), block("to_do", "Citas", checked: true),
               block("bulleted_list_item", "Bibliografía")],
        "p2": [block("paragraph", "  ")],
    ]
    transport.handler = { request in
        let parts = request.path.split(separator: "/")
        guard parts.count == 4, parts[1] == "blocks", parts[3] == "children", let body = bodies[String(parts[2])] else { return Reply(status: 404) }
        return Reply(json: ["results": body, "has_more": false])
    }
    let bodyStart = transport.requests.count
    let notes = try await source.notes(essay.origin, originID: "p1")
    let empty = try await source.notes(essay.origin, originID: "p2"), missing = try await source.notes(essay.origin, originID: "gone")
    let foreign = try await source.notes(.notion(workspace: "personal", database: "other"), originID: "p1")
    try checks.check("A Notion page body reads as plain text with list marks, skipping non-text blocks, in one GET per page",
                     notes == "Objetivo\nLeer el capítulo 3\n1. Resumen\n2. Esquema\n☑ Citas\n• Bibliografía"
                     && transport.requests[bodyStart].httpMethod == "GET" && transport.requests[bodyStart].path == "/v1/blocks/p1/children")
    try checks.check("An empty or deleted body, or a database not configured, has no description",
                     empty == nil && missing == nil && foreign == nil && transport.requests.count == bodyStart + 3)
    bodies = [:]
    try await createSchemaRecoveryChecks(checks, mapping)
    try await statusChecks(checks, root, mapping)
    try await archivedChecks(checks, mapping)
}

/// Creating on a board without «Deep Work id» never mutates schema silently and never creates without an id.
/// Explicit `addDeepWorkID(for:)` adds the column on demand (classifying HTTP errors properly). Multi-select and
/// relation project columns adapt without failing when the related page is known.
private func createSchemaRecoveryChecks(_ checks: Checks, _ mapping: NotionDatabaseMapping) async throws {
    let origin = TaskOrigin.notion(workspace: "tienda", database: mapping.databaseID)
    let change = TaskChange.create(title: "Apuntar gastos", due: nil, origin: origin, parent: nil, place: "Estudio")

    // 1. Missing «Deep Work id» → rejects cleanly, sends NO PATCH databases and creates NO page without id.
    let missing = StubTransport()
    var hasDeepWorkID = false, patchStatus = 200
    missing.handler = { request in
        if request.httpMethod == "PATCH", request.path == "/v1/databases/\(mapping.databaseID)" {
            if patchStatus != 200 { return Reply(status: patchStatus, json: ["message": "denied"]) }
            let props = request.json["properties"] as? [String: Any]
            if props?["Deep Work id"] != nil { hasDeepWorkID = true; return Reply(json: ["id": mapping.databaseID]) }
            return Reply(status: 400, json: ["message": "bad patch"])
        }
        if request.httpMethod == "POST", request.path == "/v1/pages" {
            let props = request.json["properties"] as? [String: Any] ?? [:]
            if props["Deep Work id"] != nil, !hasDeepWorkID {
                return Reply(status: 400, json: ["message": "Deep Work id is not a property that exists."])
            }
            return Reply(json: ["id": "page-added"])
        }
        return Reply(status: 404)
    }
    let source = NotionSource(workspace: "tienda", token: "secret", databases: [mapping], transport: missing)
    var rejected = ""
    do { _ = try await source.apply(TaskSourceWrite(operationID: "op-miss", change: change, origin: origin, originID: nil, localID: "l-miss")) }
    catch let TaskSourceError.rejected(400, message) { rejected = message }
    try checks.check("Missing «Deep Work id» rejects without silent PATCH or id-less create",
                     rejected.contains("Deep Work id is not a property that exists")
                     && missing.requests.map { "\($0.httpMethod ?? "") \($0.path)" } == ["POST /v1/pages"])

    // 2. Explicit `addDeepWorkID(for:)` classifies transient/auth errors instead of caching failure, then succeeds.
    patchStatus = 429
    var gotRetryable = false
    do { try await source.addDeepWorkID(for: mapping.databaseID) }
    catch TaskSourceError.retryable(429, _) { gotRetryable = true }
    patchStatus = 200
    try await source.addDeepWorkID(for: mapping.databaseID)
    let addedID = try await source.apply(TaskSourceWrite(operationID: "op-add", change: change, origin: origin, originID: nil, localID: "l-add"))
    let retryProps = missing.requests.last?.json["properties"] as? [String: Any]
    try checks.check("Explicit addDeepWorkID classifies 429, adds the column on retry, and create succeeds with «Deep Work id»",
                     gotRetryable && hasDeepWorkID && addedID == "page-added" && retryProps?["Deep Work id"] != nil)

    // 3. Project column is multi_select → retries with multi_select format and remembers.
    let multi = StubTransport()
    multi.handler = { request in
        if request.httpMethod == "POST", request.path == "/v1/pages" {
            let props = request.json["properties"] as? [String: Any] ?? [:]
            if (props["Área"] as? [String: Any])?["select"] != nil {
                return Reply(status: 400, json: ["message": "Área is expected to be multi_select."])
            }
            return Reply(json: ["id": "page-multi"])
        }
        return Reply(status: 404)
    }
    let multiSource = NotionSource(workspace: "tienda", token: "secret", databases: [mapping], transport: multi)
    let multiID = try await multiSource.apply(TaskSourceWrite(operationID: "op-ms", change: change, origin: origin, originID: nil, localID: "l-ms"))
    let multiValues = ((multi.requests.last?.json["properties"] as? [String: Any])?["Área"] as? [String: Any])?["multi_select"] as? [[String: Any]]
    try checks.check("A multi_select project column adapts on create instead of rejecting",
                     multiID == "page-multi" && multiValues?.first?["name"] as? String == "Estudio")

    // 4. Project column is relation → known related page ID is written; unknown rejects cleanly.
    let rel = StubTransport()
    rel.handler = { request in
        if request.path == "/v1/databases/\(mapping.databaseID)/query" {
            return Reply(json: ["results": [[
                "id": "p-existing", "last_edited_time": "2026-11-08T10:00:00.000Z", "url": "https://notion.so/p-existing",
                "properties": [
                    "Nombre": ["title": [["plain_text": "Vieja"]]],
                    "Estado": ["status": ["name": "Por hacer"]],
                    "Área": ["relation": [["id": "rel-estudio-1"]]],
                ],
            ]], "has_more": false])
        }
        if request.path == "/v1/pages/rel-estudio-1" {
            return Reply(json: ["id": "rel-estudio-1", "properties": ["Name": ["title": [["plain_text": "Estudio"]]]]])
        }
        if request.httpMethod == "POST", request.path == "/v1/pages" {
            let props = request.json["properties"] as? [String: Any] ?? [:]
            if (props["Área"] as? [String: Any])?["relation"] != nil { return Reply(json: ["id": "page-rel"]) }
            return Reply(status: 400, json: ["message": "Área is expected to be relation."])
        }
        return Reply(status: 404)
    }
    let relSource = NotionSource(workspace: "tienda", token: "secret", databases: [mapping], transport: rel)
    _ = try await relSource.pull(cursor: nil)
    let relID = try await relSource.apply(TaskSourceWrite(operationID: "op-rel", change: change, origin: origin, originID: nil, localID: "l-rel"))
    let relValues = ((rel.requests.last?.json["properties"] as? [String: Any])?["Área"] as? [String: Any])?["relation"] as? [[String: Any]]
    var unknownRelRejected = false
    let unknownChange = TaskChange.create(title: "Otra", due: nil, origin: origin, parent: nil, place: "Desconocido")
    do { _ = try await relSource.apply(TaskSourceWrite(operationID: "op-rel-2", change: unknownChange, origin: origin, originID: nil, localID: "l-rel-2")) }
    catch TaskSourceError.rejected(400, _) { unknownRelRejected = true }
    try checks.check("A relation project column uses the learned related page id and rejects unknown ones",
                     relID == "page-rel" && relValues?.first?["id"] as? String == "rel-estudio-1" && unknownRelRejected)
}

/// Completing a waiting task changes the one status that also holds «Esperando»: applied, and undo restores it exactly.
private func statusChecks(_ checks: Checks, _ root: URL, _ mapping: NotionDatabaseMapping) async throws {
    let transport = StubTransport()
    var status = "Esperando", edits = 10
    func current() -> [String: Any] { page("w1", title: "Respuesta", status: status, edited: "2026-11-08T09:\(edits):00.000Z") }
    transport.handler = { request in
        if request.path.hasSuffix("/query") { return Reply(json: ["results": [current()], "has_more": false]) }
        guard request.path == "/v1/pages/w1" else { return Reply(status: 404) }
        if request.httpMethod == "PATCH" {
            let properties = request.json["properties"] as? [String: Any]
            if let name = ((properties?["Estado"] as? [String: Any])?["status"] as? [String: Any])?["name"] as? String {
                // Like Notion: an option the board does not have is refused.
                guard ["Pendiente", "Esperando", "Hecho"].contains(name) else {
                    return Reply(status: 400, json: ["message": "Invalid status option. Status option \"\(name)\" does not exist."])
                }
                status = name
            }
            edits += 1
        }
        return Reply(json: current())
    }
    let tasks = try engine(root, "notion-status", [NotionSource(workspace: "personal", token: "secret", databases: [mapping], transport: transport)])
    await tasks.refresh()
    let done = TaskWriteUnit(title: "Hecho", writes: [TaskWrite(.complete, taskID: tasks.store.items[0].id)])
    let applied = await tasks.confirm(units: [done])
    await tasks.refresh()
    let completedStatus = status
    try checks.check("A Notion check writes the board's done status and stays completed after refresh",
                     completedStatus == "Hecho" && tasks.store.items.first?.completed == true
                     && tasks.store.items.first?.status == "Hecho")
    let undone = await tasks.undo(unitID: done.id)
    try checks.check("Completing a waiting Notion task is applied and its undo restores the exact previous status",
                     applied[0].status == .applied && undone?.status == .undone && status == "Esperando")
    status = "En revisión"; edits += 1
    await tasks.refresh()
    try checks.check("A page under review in Notion still reads as done", tasks.store.items.first?.completed == true)
}

/// A page archived in Notion leaves incremental queries; the periodic full read removes it from the cache.
private func archivedChecks(_ checks: Checks, _ mapping: NotionDatabaseMapping) async throws {
    let transport = StubTransport()
    transport.handler = { _ in Reply(json: ["results": [], "has_more": false]) }
    var now = ISO8601DateFormatter().date(from: "2026-11-08T10:00:00Z")!
    let source = NotionSource(workspace: "personal", token: "secret", databases: [mapping], transport: transport, now: { now })
    let first = try await source.pull(cursor: nil)
    now = now.addingTimeInterval(60)
    let soon = try await source.pull(cursor: first.cursor)
    now = now.addingTimeInterval(15 * 60)
    let later = try await source.pull(cursor: soon.cursor)
    try checks.check("Notion reads everything again every 15 min so archived pages leave the cache",
                     !soon.replacesAll && later.replacesAll && transport.requests.last!.json["filter"] == nil)
    transport.requests = []
    transport.handler = { _ in Reply(json: ["id": "p9", "object": "page"]) }
    let origin = TaskOrigin.notion(workspace: "personal", database: mapping.databaseID)
    let copy = TaskItem(origin: origin, originID: "p9", title: "Leer", version: "v1")
    _ = try await source.apply(TaskSourceWrite(operationID: "o1", change: .delete, origin: origin, originID: "p9", localID: "l1"))
    _ = try await source.apply(TaskSourceWrite(operationID: "o2", change: .restore(copy), origin: origin, originID: "p9", localID: "l1"))
    try checks.check("A Notion delete sends the page to the trash and its undo takes the same page out",
                     transport.requests.map(\.httpMethod) == ["PATCH", "PATCH"] && transport.requests.allSatisfy { $0.url?.path.hasSuffix("/pages/p9") == true }
                     && transport.requests[0].json["archived"] as? Bool == true && transport.requests[1].json["archived"] as? Bool == false
                     && transport.requests.allSatisfy { $0.json["properties"] == nil })
}

func credentialChecks(_ checks: Checks) throws {
    let secrets = MemorySecrets(), credentials = TaskCredentials(store: secrets)
    try credentials.setTodoistToken("t"); try credentials.setNotionToken("n1", workspace: "personal"); try credentials.setNotionToken("n2", workspace: "Tienda")
    try checks.check("Tokens use one generic password per origin and workspace",
                     secrets.values["Deep Work · Todoist/token"] == "t" && secrets.values["Deep Work · Notion personal/token"] == "n1"
                     && (try credentials.notionToken(workspace: "Tienda")) == "n2")
    try credentials.setTodoistToken(nil)
    try checks.check("Clearing a token deletes it", try credentials.todoistToken() == nil)
    try credentials.setNotionToken(" ntn_abc\n", workspace: "bazar")
    secrets.values["Deep Work · Notion viejo/token"] = "ntn_def \n"
    try checks.check("A pasted token loses spaces and line breaks, also one saved before",
                     secrets.values["Deep Work · Notion bazar/token"] == "ntn_abc" && (try credentials.notionToken(workspace: "viejo")) == "ntn_def")
}

/// «Asignarme» on a board that answers as Notion: what is written, by whom, and what is left when somebody else was first.
private func claimChecks(_ checks: Checks, _ root: URL, _ mapping: NotionDatabaseMapping) async throws {
    var mapping = mapping; mapping.assignee = "39d2ac50-fa88-40a5-89c5-dfa3b2314c69"
    let me: [String: Any] = ["object": "user", "id": mapping.assignee!], other: [String: Any] = ["object": "user", "id": "u-2", "name": "Hugo"]
    var pages: [String: (title: String, status: String, people: [[String: Any]], edited: Int)] = [
        "f1": ("Libre", "Pendiente", [], 1), "f2": ("Del Backlog", "Algún día", [], 1), "f3": ("Me la quitan", "Pendiente", [], 1), "f4": ("Ya hecha", "Hecho", [], 1),
    ], patches: [[String: [String: Any]]] = []
    func reply(_ id: String) -> [String: Any] { let p = pages[id]!; return page(id, title: p.title, status: p.status, edited: String(format: "2026-11-08T10:%02d:00.000Z", p.edited), people: p.people) }
    let board = StubTransport()
    board.handler = { request in
        if request.path.hasSuffix("/query") { return Reply(json: ["results": pages.keys.sorted().map(reply), "has_more": false]) }
        let id = String(request.path.split(separator: "/").last ?? "")
        guard pages[id] != nil else { return Reply(status: 404) }
        if request.httpMethod == "PATCH", let properties = request.json["properties"] as? [String: [String: Any]] {
            patches.append(properties); pages[id]!.edited += 1
            if let people = properties["Persona"]?["people"] as? [[String: Any]] { pages[id]!.people = people }
            if let status = (properties["Estado"]?["status"] as? [String: Any])?["name"] as? String { pages[id]!.status = status }
        }
        return Reply(json: reply(id))
    }
    let store = TaskStore(directory: root.appendingPathComponent("claim-\(UUID().uuidString)"))
    let engine = TaskSyncEngine(store: store, sources: [NotionSource(workspace: "bazar", token: "secret", databases: [mapping], transport: board)], sleep: { _ in })
    await engine.refresh()
    func item(_ id: String) -> TaskItem? { store.items.first { $0.originID == id } }
    func take(_ id: String) async -> TaskWriteUnit? { await engine.confirm(units: [TaskWriteUnit(title: id, writes: [TaskWrite(.take, taskID: item(id)!.id)])]).first }
    try checks.check("claim: nobody's open ones are read apart, and a done one is of no use", store.items.map(\.originID).sorted() == ["f1", "f2", "f3"] && store.items.allSatisfy { $0.claim == .free })

    let plain = await take("f1")
    try checks.check("claim: taking one writes him as its person and nothing else", plain?.status == .applied && patches.count == 1 && patches[0].keys.sorted() == ["Persona"]
                     && ((patches[0]["Persona"]?["people"] as? [[String: Any]])?.first?["id"] as? String) == mapping.assignee && item("f1")?.claim == nil)

    let late = await take("f2")
    try checks.check("claim: from the Backlog it also goes to the open status, and is no longer «algún día»",
                     late?.status == .applied && pages["f2"]!.status == "Pendiente" && item("f2")!.labels.isEmpty && item("f2")!.claim == nil)
    let back = await engine.undo(unitID: late!.id)
    try checks.check("claim: «Deshacer» leaves it as it was, nobody's and in the Backlog",
                     back?.status == .undone && pages["f2"]!.people.isEmpty && pages["f2"]!.status == "Algún día" && item("f2")!.claim == .free)

    // Between seeing it and pressing, somebody else took it: nothing is written, and it is not left among his.
    pages["f3"]!.people = [other]; pages["f3"]!.edited += 1
    let sent = patches.count, lost = await take("f3")
    try checks.check("claim: one that somebody else has taken meanwhile is not taken from them", lost?.status == .conflict && patches.count == sent && item("f3")!.claim == .other
                     && (pages["f3"]!.people.first?["id"] as? String) == "u-2")
    await engine.refresh()
    try checks.check("claim: and it leaves with the next reading", item("f3") == nil)

    // Taken and done with no connection: neither goes against the other.
    let id = item("f2")!.id
    engine.record([TaskWriteUnit(title: "a", writes: [TaskWrite(.take, taskID: id)]), TaskWriteUnit(title: "b", writes: [TaskWrite(.complete, taskID: id)])])
    await engine.resume()
    try checks.check("claim: taken and completed one behind the other, both get there", engine.units.suffix(2).allSatisfy { $0.status == .applied } && pages["f2"]!.status == "Hecho" && (pages["f2"]!.people.first?["id"] as? String) == me["id"] as? String)

    // Somebody else changed it after: taking it back would step on that.
    pages["f1"]!.title = "Libre, con más detalle"; pages["f1"]!.edited += 1
    let refused = await engine.undo(unitID: plain!.id)
    try checks.check("claim: changed in its board after taking it, «Deshacer» does not touch it", refused?.status == .undoConflict && pages["f1"]!.people.count == 1)
    let old = try JSONDecoder().decode(TaskItem.self, from: JSONSerialization.data(withJSONObject: { () -> Any in
        var all = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(item("f1")!)) as! [String: Any]; all["claim"] = nil; return all }()))
    try checks.check("claim: a task kept by an earlier version is his", old.claim == nil)
}
