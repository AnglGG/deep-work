import Foundation
import TasksAdapter
import TasksDomain

/// Minimal Todoist v1 server: Sync reads and commands (idempotent by `uuid`) and GET /tasks/{id}.
final class FakeTodoist {
    var items: [String: [String: Any]] = [:]
    var processed: [String: [String: String]] = [:]
    var token = 1
    var changed: [String] = []
    var loseNextCommand = false
    var commandStatus: [String: Any]?

    func handle(_ request: URLRequest) throws -> Reply {
        if request.httpMethod == "GET", request.path.hasPrefix("/api/v1/tasks/") {
            guard let item = items[String(request.path.dropFirst("/api/v1/tasks/".count))] else { return Reply(status: 404, json: ["error": "Task not found"]) }
            return Reply(json: item)
        }
        guard request.path == "/api/v1/sync" else { return Reply(status: 404) }
        if !request.commands.isEmpty { return command(request.commands[0]) }
        let full = request.form["sync_token"] == "*"
        let list = full ? Array(items.values) : changed.compactMap { items[$0] ?? ["id": $0, "content": "", "is_deleted": true] }
        changed = []; token += 1
        return Reply(json: ["sync_token": "t\(token)", "full_sync": full, "items": list,
                            "projects": full ? [["id": "p1", "name": "Inbox"]] : [],
                            "sections": full ? [["id": "s1", "name": "Deep Work pruebas"]] : []])
    }

    func command(_ command: [String: Any]) -> Reply {
        let uuid = command["uuid"] as! String, args = command["args"] as! [String: Any]
        if let status = commandStatus { commandStatus = nil; return Reply(json: ["sync_status": [uuid: status]]) }
        var mapping = processed[uuid] ?? [:]
        if processed[uuid] == nil {
            switch command["type"] as! String {
            case "item_add":
                let id = "n\(items.count + 1)"
                items[id] = ["id": id, "content": args["content"]!, "project_id": "p1", "section_id": args["section_id"] ?? NSNull(),
                             "priority": 1, "labels": [String](), "checked": false, "updated_at": "u\(token)"]
                if let due = args["due"] as? [String: Any] { items[id]?["due"] = due }
                mapping[command["temp_id"] as! String] = id
            case "item_close": items[args["id"] as! String]?["checked"] = true
            case "item_update":
                for (key, value) in args where key != "id" { items[args["id"] as! String]?[key] = value }
            case "item_move":
                items[args["id"] as! String]?["project_id"] = args["project_id"] ?? "p1"; items[args["id"] as! String]?["section_id"] = args["section_id"] ?? NSNull()
            case "item_delete": items[args["id"] as! String] = nil
            default: break
            }
            if let id = args["id"] as? String ?? mapping.values.first { items[id]?["updated_at"] = "u\(token)-\(uuid.prefix(4))"; changed.append(id) }
            processed[uuid] = mapping
        }
        if loseNextCommand { loseNextCommand = false; return Reply(lost: true) }
        return Reply(json: ["sync_status": [uuid: "ok"], "temp_id_mapping": mapping])
    }
}

func todoistChecks(_ checks: Checks, _ root: URL) async throws {
    let server = FakeTodoist(), transport = StubTransport()
    transport.handler = server.handle
    server.items["a"] = ["id": "a", "content": "Práctica 4", "project_id": "p1", "section_id": "s1", "priority": 4, "labels": ["foco"],
                         "due": ["date": "2026-11-08T15:00:00"], "deadline": ["date": "2026-11-12", "lang": "es"],
                         "duration": ["amount": 90, "unit": "minute"], "checked": false, "updated_at": "u1",
                         "description": "Entregar en **PDF**\n- portada"]
    server.items["b"] = ["id": "b", "content": "Sub", "project_id": "p1", "parent_id": "a", "priority": 1, "labels": ["algun-dia"],
                         "checked": false, "updated_at": "u1"]
    server.items["c"] = ["id": "c", "content": "Cerrada", "project_id": "p1", "priority": 1, "labels": [String](),
                         "checked": true, "completed_at": "2026-11-10T15:22:41.612000Z", "updated_at": "u1"]
    let source = TodoistSource(token: "secret", transport: transport)
    let first = try await source.pull(cursor: nil)
    try checks.check("A done Todoist task keeps when it was closed; an open one has no time",
                     first.items.first { $0.originID == "c" }?.completedAt == "2026-11-10T15:22:41.612000Z"
                     && first.items.first { $0.originID == "a" }?.completedAt == nil)
    server.items["c"] = nil
    let a = first.items.first { $0.originID == "a" }!
    let onDemand = try await source.notes(.todoist, originID: "a")
    try checks.check("Todoist `description` is kept as the task's notes; a task without one has none, and no extra request is made",
                     a.notes == "Entregar en **PDF**\n- portada" && first.items.first { $0.originID == "b" }?.notes == nil
                     && onDemand == nil)
    try checks.check("Todoist `deadline` is read apart from `due`; a task without one has none",
                     a.deadline == "2026-11-12" && a.due?.date == "2026-11-08" && first.items.first { $0.originID == "b" }?.deadline == nil)
    try checks.check("Todoist full sync maps project/section, priority, labels, due time, duration and subtasks",
                     first.replacesAll && a.project == "Inbox / Deep Work pruebas" && a.priority == 1 && a.labels == ["foco"]
                     && a.due == TaskDue(date: "2026-11-08", time: "15:00") && a.estimateMinutes == 90 && a.version == "u1"
                     && first.items.first { $0.originID == "b" }!.parentOriginID == "a")
    try checks.check("Token sent as bearer header, not in the body",
                     transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer secret" && transport.requests[0].form["sync_token"] == "*")
    server.items["a"]!["content"] = "Práctica 4 (móvil)"; server.items["a"]!["updated_at"] = "u2"; server.changed = ["a", "b"]; server.items["b"] = nil
    let restarted = TodoistSource(token: "secret", transport: transport)
    let second = try await restarted.pull(cursor: first.cursor)
    try checks.check("Incremental sync sends the stored sync_token and keeps names after a restart",
                     transport.requests.last!.form["sync_token"] == "t2" && !second.replacesAll && second.removed == ["b"]
                     && second.items.map(\.title) == ["Práctica 4 (móvil)"] && second.items[0].project == "Inbox / Deep Work pruebas")

    // Engine + Todoist: lost answer to a create, retried with the same uuid and temp_id.
    let sections = TodoistSource(token: "secret", transport: transport, createSectionID: "s1")
    let tasks = try engine(root, "todoist", [sections])
    await tasks.refresh()
    server.loseNextCommand = true
    let create = TaskWrite(.create(title: "Prueba", due: TaskDue(date: "2026-11-09"), origin: .todoist, parent: nil))
    let before = transport.requests.count
    let result = await tasks.confirm(units: [TaskWriteUnit(title: "Crear", writes: [create])])
    let commands = transport.requests[before...].flatMap(\.commands)
    try checks.check("Retry with the same uuid does not duplicate the task",
                     result[0].status == .applied && commands.count == 2 && Set(commands.map { $0["uuid"] as! String }) == [create.operationID]
                     && commands.allSatisfy { $0["temp_id"] as? String == create.taskID && ($0["args"] as! [String: Any])["section_id"] as? String == "s1" }
                     && server.items.values.filter { $0["content"] as? String == "Prueba" }.count == 1)
    let placed = TaskWrite(.create(title: "En proyecto", due: nil, origin: .todoist, parent: nil, place: "p9/s2"))
    let placedFrom = transport.requests.count
    _ = await tasks.confirm(units: [TaskWriteUnit(title: "Crear", writes: [placed])])
    let placedArgs = transport.requests[placedFrom...].flatMap(\.commands).first { $0["type"] as? String == "item_add" }?["args"] as? [String: Any]
    try checks.check("A create with a place goes to that project and section, not the default one",
                     placedArgs?["project_id"] as? String == "p9" && placedArgs?["section_id"] as? String == "s2")
    let linked = TaskWrite(.create(title: "Con enlace", due: nil, origin: .todoist, parent: nil, link: "https://a.es/b?x=1&y=2")), linkedFrom = transport.requests.count
    _ = await tasks.confirm(units: [TaskWriteUnit(title: "Crear", writes: [linked])])
    let linkedArgs = transport.requests[linkedFrom...].flatMap(\.commands).first { $0["type"] as? String == "item_add" }?["args"] as? [String: Any]
    try checks.check("The link goes in Todoist's description, whole, and is there to open", linkedArgs?["description"] as? String == "https://a.es/b?x=1&y=2" && tasks.store.item(id: linked.taskID)?.link == "https://a.es/b?x=1&y=2")
    // Only its words: Todoist works out the date, and keeps «every monday» without where it began.
    let weekly = TaskWrite(.create(title: "Sacar la basura", due: TaskDue(date: "2026-11-09"), origin: .todoist, parent: nil, repeats: "FREQ=WEEKLY;BYDAY=MO")), weeklyFrom = transport.requests.count
    _ = await tasks.confirm(units: [TaskWriteUnit(title: "Crear", writes: [weekly])])
    let weeklyDue = (transport.requests[weeklyFrom...].flatMap(\.commands).first { $0["type"] as? String == "item_add" }?["args"] as? [String: Any])?["due"] as? [String: String]
    try checks.check("One that repeats is asked for in words, from its first day on", weeklyDue == ["string": "every monday starting 9 Nov 2026", "lang": "en"])
    let created = tasks.store.item(id: create.taskID)!
    let labelled = await tasks.confirm(units: [TaskWriteUnit(title: "Esperando", writes: [TaskWrite(.setLabel(TaskLabels.waiting, add: true), taskID: created.id)])])
    try checks.check("Label change sends the full label list", labelled[0].status == .applied && server.items[created.originID]!["labels"] as? [String] == ["esperando"])
    let prioritized = await tasks.confirm(units: [TaskWriteUnit(title: "Prioridad", writes: [TaskWrite(.setPriority(1), taskID: created.id)])])
    try checks.check("Priority 1 is Todoist's 4 and reads back as 1", prioritized[0].status == .applied
                     && server.items[created.originID]!["priority"] as? Int == 4 && tasks.store.item(id: created.id)?.priority == 1)
    let movedFrom = transport.requests.count
    let rehomed = await tasks.confirm(units: [TaskWriteUnit(title: "Mover", writes: [TaskWrite(.move(to: .todoist, place: "p2"), taskID: created.id)])])[0]
    let returned = await tasks.undo(unitID: rehomed.id), moves = transport.requests[movedFrom...].flatMap(\.commands).filter { $0["type"] as? String == "item_move" }.map { $0["args"] as! [String: String] }
    try checks.check("Another project is Todoist's own move, and undoing it names only the section it was in", rehomed.status == .applied && returned?.status == .undone
                     && moves == [["id": created.originID, "project_id": "p2"], ["id": created.originID, "section_id": "s1"]])
    // A bare date would erase «every day» in Todoist, and no undo brings it back: it is refused before it leaves.
    server.items["rec"] = ["id": "rec", "content": "Regar", "project_id": "p1", "priority": 1, "labels": [String](), "checked": false, "updated_at": "u1",
                           "due": ["date": "2026-11-08", "is_recurring": true, "string": "every day"]]
    server.changed = ["rec"]; await tasks.refresh()
    let repeating = tasks.store.items.first { $0.originID == "rec" }!, sentBefore = transport.requests.flatMap(\.commands).count
    let moved = await tasks.confirm(units: [TaskWriteUnit(title: "Fecha", writes: [TaskWrite(.setDue(TaskDue(date: "2026-11-09")), taskID: repeating.id)])])
    try checks.check("The date of a repeating Todoist task is never overwritten", repeating.repeats == "every day" && moved[0].status == .failed
                     && transport.requests.flatMap(\.commands).count == sentBefore)
    server.commandStatus = ["error_code": 22, "error": "Item not found", "http_code": 404]
    let rejected = await tasks.confirm(units: [TaskWriteUnit(title: "Hecho", writes: [TaskWrite(.complete, taskID: created.id)])])
    try checks.check("Command error in sync_status is a per-item rejection", rejected[0].status == .failed)
    transport.handler = { _ in Reply(status: 429, json: ["error": "Too many requests"], headers: ["Retry-After": "5"]) }
    do { _ = try await source.pull(cursor: first.cursor); try checks.check("429 must throw", false) }
    catch { try checks.check("HTTP 429 is retryable with Retry-After", error as? TaskSourceError == .retryable(status: 429, retryAfter: 5)) }
    transport.handler = server.handle

    // Delete and its undo: item_delete, then item_add of the copy in its project and section.
    await tasks.refresh()
    let practice = tasks.store.items.first { $0.originID == "a" }!
    let deletion = TaskWriteUnit(title: "Borrar", writes: [TaskWrite(.delete, taskID: practice.id)])
    let start = transport.requests.count
    let deleted = await tasks.confirm(units: [deletion])
    let undone = await tasks.undo(unitID: deletion.id)
    let sent = transport.requests[start...].flatMap(\.commands)
    let add = sent.last.flatMap { $0["args"] as? [String: Any] }
    let back = tasks.store.item(id: practice.id)
    try checks.check("A delete is item_delete; its undo adds the copy back to its project and section under the same local id",
                     practice.placeID == "p1/s1" && deleted[0].status == .applied && undone?.status == .undone
                     && sent.map { $0["type"] as! String } == ["item_delete", "item_add"]
                     && add?["project_id"] as? String == "p1" && add?["section_id"] as? String == "s1" && add?["labels"] as? [String] == practice.labels
                     && (add?["duration"] as? [String: Any])?["amount"] as? Int == practice.estimateMinutes
                     && (add?["deadline"] as? [String: Any])?["date"] as? String == "2026-11-12"
                     && back.map { $0.originID != "a" && server.items[$0.originID] != nil && $0.title == practice.title } == true)

    // One that repeats goes back with its words, in their language, and its day: the date alone would leave it for once.
    server.items["rec"]!["due"] = ["date": "2026-11-08", "is_recurring": true, "string": "cada día", "lang": "es"]; server.changed = ["rec"]; await tasks.refresh()
    let habit = tasks.store.items.first { $0.originID == "rec" }!, bin = TaskWriteUnit(title: "Borrar", writes: [TaskWrite(.delete, taskID: habit.id)]), from = transport.requests.count
    _ = await tasks.confirm(units: [bin]); let kept = await tasks.undo(unitID: bin.id)
    let due = (transport.requests[from...].flatMap(\.commands).last?["args"] as? [String: Any])?["due"] as? [String: Any]
    try checks.check("A repeating task put back repeats as it did", kept?.status == .undone && due?["string"] as? String == "cada día" && due?["lang"] as? String == "es"
                     && due?["date"] as? String == "2026-11-08" && tasks.store.item(id: habit.id)?.repeats == "cada día")
}
