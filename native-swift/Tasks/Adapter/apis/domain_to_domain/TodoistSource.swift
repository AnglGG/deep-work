import Foundation

/// Todoist API v1. Reads with the incremental Sync endpoint (`sync_token`); writes are Sync commands whose `uuid`
/// is the operation id, so a retry is answered «ok» without a second copy (measured in block 0).
public final class TodoistSource: TaskSource {
    public let cursorKey = "todoist"
    /// A command with a `uuid` the server already processed is answered «ok» without a second copy (block 0).
    public let idempotentCreates = true
    let token: String
    let transport: TaskTransport
    let base = URL(string: "https://api.todoist.com/api/v1/")!
    let createProjectID: String?
    let createSectionID: String?
    /// Project and section names, carried in the cursor so an incremental read after a restart still has them.
    var names = Names()

    struct Names: Codable {
        var token = "*"
        var projects: [String: String] = [:]
        var sections: [String: String] = [:]
    }

    /// New tasks go to `createProjectID`/`createSectionID` (Todoist's Inbox when both are nil).
    public init(token: String, transport: TaskTransport = URLSessionTaskTransport(), createProjectID: String? = nil, createSectionID: String? = nil) {
        self.token = token; self.transport = transport; self.createProjectID = createProjectID; self.createSectionID = createSectionID
    }

    public func handles(_ origin: TaskOrigin) -> Bool { origin == .todoist }

    public func pull(cursor: String?) async throws -> TaskPull {
        names = cursor.flatMap { try? JSONDecoder().decode(Names.self, from: Data($0.utf8)) } ?? Names()
        let full = names.token == "*"
        let response = try await sync(["sync_token": names.token, "resource_types": "[\"items\",\"projects\",\"sections\"]"])
        for project in response["projects"] as? [[String: Any]] ?? [] {
            guard let id = project["id"] as? String else { continue }
            names.projects[id] = project["is_deleted"] as? Bool == true ? nil : project["name"] as? String
        }
        for section in response["sections"] as? [[String: Any]] ?? [] {
            guard let id = section["id"] as? String else { continue }
            names.sections[id] = section["is_deleted"] as? Bool == true ? nil : section["name"] as? String
        }
        var items: [TaskItem] = [], removed: [String] = []
        for object in response["items"] as? [[String: Any]] ?? [] {
            if object["is_deleted"] as? Bool == true { (object["id"] as? String).map { removed.append($0) }; continue }
            if let item = item(object) { items.append(item) }
        }
        names.token = response["sync_token"] as? String ?? names.token
        let cursor = String(decoding: try JSONEncoder().encode(names), as: UTF8.self)
        return TaskPull(items: items, removed: removed, cursor: cursor, replacesAll: full || response["full_sync"] as? Bool == true)
    }

    public func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? {
        let request = HTTP.request(base.appendingPathComponent("tasks/\(originID)"), method: "GET", token: token)
        let (data, response) = try await transport.send(request)
        if response.statusCode == 404 { return nil }
        let object = try HTTP.json(HTTP.checked(data, response))
        if object["is_deleted"] as? Bool == true { return nil }
        return item(object)
    }

    public func apply(_ write: TaskSourceWrite) async throws -> String? {
        var args: [String: Any] = [:], type = "item_update"
        if let id = write.originID { args["id"] = id }
        switch write.change {
        case .complete: type = "item_close"
        case .uncomplete: type = "item_uncomplete"
        case let .setDue(due):
            // A bare date would erase the repetition («every day»), and undoing would not bring it back.
            if write.current?.repeats != nil { throw TaskSourceError.rejected(status: 0, message: "se repite: cambia su fecha en Todoist") }
            args["due"] = Self.due(due)
        case let .setTitle(title): args["content"] = title
        case let .setEstimate(minutes): args["duration"] = minutes.map { ["amount": $0, "unit": "minute"] } ?? NSNull()
        case let .setPriority(value): args["priority"] = 5 - value
        case let .setLabel(label, add):
            var labels = write.current?.labels ?? []
            labels.removeAll { $0 == label }
            if add { labels.append(label) }
            args["labels"] = labels
        case let .move(_, place):
            // One or the other: a section says its project.
            let parts = place?.split(separator: "/").map(String.init) ?? []
            guard let project = parts.first else { throw TaskSourceError.rejected(status: 0, message: "missing project") }
            type = "item_move"; args[parts.count > 1 ? "section_id" : "project_id"] = parts.count > 1 ? parts[1] : project
        case .take, .leave: throw TaskSourceError.rejected(status: 0, message: "nobody's tasks are of a Notion board")
        case .setStatus: throw TaskSourceError.rejected(status: 0, message: "status is a Notion property")
        case let .create(title, due, _, _, place, link, repeats):
            type = "item_add"
            args["content"] = title
            if let link { args["description"] = link }
            if let due { args["due"] = Self.due(due) }
            // Only the words: with its date apart they would be kept as they are, with where they began.
            if let rule = repeats.flatMap { TaskRule($0) } { args["due"] = ["string": rule.todoist + (due.map { " starting " + Self.spoken($0.date) } ?? ""), "lang": "en"] }
            if let parent = write.parentOriginID { args["parent_id"] = parent }
            else if let place = place?.split(separator: "/").map(String.init), let project = place.first {
                args["project_id"] = project
                if place.count > 1 { args["section_id"] = place[1] }
            } else { createProjectID.map { args["project_id"] = $0 }; createSectionID.map { args["section_id"] = $0 } }
        case .delete: type = "item_delete"
        case let .restore(copy):
            // A new task with the deleted one's fields; comments and the old id do not come back. With its day and its words, it repeats as it did.
            type = "item_add"; args = ["content": copy.title, "priority": 5 - copy.priority, "labels": copy.labels]
            if let notes = copy.notes { args["description"] = notes }
            if let due = copy.due {
                var again = Self.due(due) as? [String: Any] ?? [:]
                if let words = copy.repeats, words != "sí" { again["string"] = words; again["is_recurring"] = true; copy.repeatsLanguage.map { again["lang"] = $0 } }
                args["due"] = again
            }
            if let minutes = copy.estimateMinutes { args["duration"] = ["amount": minutes, "unit": "minute"] }
            if let deadline = copy.deadline { args["deadline"] = ["date": deadline] }
            if let parent = copy.parentOriginID { args["parent_id"] = parent }
            else if let place = copy.placeID?.split(separator: "/").map(String.init), let project = place.first {
                args["project_id"] = project
                if place.count > 1 { args["section_id"] = place[1] }
            }
        }
        var temp = write.originID == nil ? write.localID : nil
        if case .restore = write.change { temp = write.localID }
        let mapping = try await command(type, args, uuid: write.operationID, tempID: temp)
        if case .restore = write.change { return temp.flatMap { mapping[$0] } }
        return temp.flatMap { mapping[$0] } ?? write.originID
    }

    public func repeats(_ origin: TaskOrigin) -> Bool { true }
    public func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        _ = try await command("item_delete", ["id": originID], uuid: operationID, tempID: nil)
    }

    /// Creates retry with the same `uuid`/`temp_id`, so Todoist never leaves one uncertain.
    public func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }

    // MARK: Wire format

    func command(_ type: String, _ args: [String: Any], uuid: String, tempID: String?) async throws -> [String: String] {
        var command: [String: Any] = ["type": type, "uuid": uuid, "args": args]
        if let tempID { command["temp_id"] = tempID }
        let response = try await sync(["commands": String(decoding: HTTP.body([command]), as: UTF8.self)])
        let status = (response["sync_status"] as? [String: Any])?[uuid]
        if status as? String == "ok" { return response["temp_id_mapping"] as? [String: String] ?? [:] }
        let error = status as? [String: Any]
        let code = error?["http_code"] as? Int ?? 0
        let text = error?["error"] as? String ?? "missing sync status"
        if code == 429 || code >= 500 { throw TaskSourceError.retryable(status: code, retryAfter: nil) }
        throw TaskSourceError.rejected(status: code, message: text)
    }

    func sync(_ form: [String: String]) async throws -> [String: Any] {
        let body = form.sorted { $0.key < $1.key }.map { "\($0.key)=\(Self.encode($0.value))" }.joined(separator: "&")
        let request = HTTP.request(base.appendingPathComponent("sync"), method: "POST", token: token,
                                   headers: ["Content-Type": "application/x-www-form-urlencoded"], body: Data(body.utf8))
        let (data, response) = try await transport.send(request)
        return try HTTP.json(HTTP.checked(data, response))
    }

    static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed)!
    }

    /// «28 Dec 2026».
    static func spoken(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }, months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return parts.count == 3 && (1...12).contains(parts[1]) ? "\(parts[2]) \(months[parts[1] - 1]) \(parts[0])" : day
    }
    static func due(_ due: TaskDue?) -> Any {
        guard let due else { return NSNull() }
        return ["date": due.time.map { "\(due.date)T\($0):00" } ?? due.date]
    }

    func item(_ object: [String: Any]) -> TaskItem? {
        guard let id = object["id"] as? String, let title = object["content"] as? String else { return nil }
        var project = (object["project_id"] as? String).flatMap { names.projects[$0] } ?? ""
        if let section = (object["section_id"] as? String).flatMap({ names.sections[$0] }) { project += " / " + section }
        let duration = object["duration"] as? [String: Any]
        let amount = duration?["amount"] as? Int
        var task = TaskItem(origin: .todoist, originID: id, title: title, project: project,
                        priority: 5 - (object["priority"] as? Int ?? 1), labels: object["labels"] as? [String] ?? [],
                        due: Self.due((object["due"] as? [String: Any])?["date"] as? String),
                        estimateMinutes: amount.map { duration?["unit"] as? String == "day" ? $0 * 1440 : $0 },
                        parentOriginID: object["parent_id"] as? String, completed: object["checked"] as? Bool ?? false,
                        version: object["updated_at"] as? String ?? "", url: "https://app.todoist.com/app/task/\(id)")
        if let due = object["due"] as? [String: Any], due["is_recurring"] as? Bool == true { task.repeats = due["string"] as? String ?? "sí"; task.repeatsLanguage = due["lang"] as? String }
        task.completedAt = task.completed ? object["completed_at"] as? String : nil
        task.notes = (object["description"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        task.deadline = ((object["deadline"] as? [String: Any])?["date"] as? String).map { String($0.prefix(10)) }
        task.placeID = (object["project_id"] as? String).map { project in
            (object["section_id"] as? String).map { project + "/" + $0 } ?? project
        }
        return task
    }

    /// "2026-11-08", floating "2026-11-08T10:00:00" or UTC "2026-11-08T09:00:00Z" (shown in local time).
    static func due(_ text: String?) -> TaskDue? {
        guard let text else { return nil }
        if text.hasSuffix("Z"), let date = ISO8601DateFormatter().date(from: text) {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            return TaskDue(date: String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!),
                           time: String(format: "%02d:%02d", parts.hour!, parts.minute!))
        }
        let parts = text.split(separator: "T")
        return TaskDue(date: String(parts[0]), time: parts.count > 1 ? String(parts[1].prefix(5)) : nil)
    }
}
