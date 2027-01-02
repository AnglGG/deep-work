import Foundation

public enum NotionStatusKind: String, Codable, Hashable { case status, select }

/// How one Notion database maps to tasks. Someday/waiting status values surface as the bucket labels.
public struct NotionDatabaseMapping: Codable, Hashable {
    public var databaseID: String
    public var titleProperty: String
    public var dateProperty: String?
    public var statusProperty: String
    public var statusKind: NotionStatusKind
    public var doneValue: String
    /// Written when a task is reopened or leaves someday/waiting.
    public var openValue: String
    public var somedayValue: String?
    public var waitingValue: String?
    /// Statuses that close a task without doing it (e.g. «Cancelado»): those pages are not read, like someone
    /// else's, and a cached one leaves at the next full read.
    public var closedValues: [String]?
    public var estimateProperty: String?
    /// Select with options «P1»…«P4»; empty reads as priority 4.
    public var priorityProperty: String?
    /// Select, multi-select (first value) or relation (title of the first related page).
    public var projectProperty: String?
    /// Rich text property required in every configured database; holds the operation id of a create.
    public var deepWorkIDProperty: String
    /// People property and the person (name or Notion user id) whose tasks are read: a shared board shows only
    /// Ángel's tasks, plus the unassigned ones Deep Work created; the rest of the unassigned come marked `.free`, and those of
    /// somebody else are not read. Both absent: every task is read as his.
    public var assigneeProperty: String?
    public var assignee: String?

    public init(databaseID: String, titleProperty: String, dateProperty: String? = nil, statusProperty: String,
                statusKind: NotionStatusKind = .status, doneValue: String, openValue: String, somedayValue: String? = nil,
                waitingValue: String? = nil, estimateProperty: String? = nil, projectProperty: String? = nil,
                deepWorkIDProperty: String = "Deep Work id", assigneeProperty: String? = nil, assignee: String? = nil,
                priorityProperty: String? = nil) {
        self.databaseID = databaseID; self.titleProperty = titleProperty; self.dateProperty = dateProperty
        self.statusProperty = statusProperty; self.statusKind = statusKind; self.doneValue = doneValue; self.openValue = openValue
        self.somedayValue = somedayValue; self.waitingValue = waitingValue; self.estimateProperty = estimateProperty
        self.projectProperty = projectProperty; self.deepWorkIDProperty = deepWorkIDProperty
        self.assigneeProperty = assigneeProperty; self.assignee = assignee; self.priorityProperty = priorityProperty
    }
}

/// One Notion workspace (one integration token) and its configured databases. Incremental reads filter by
/// `last_edited_time`. Notion has no idempotency key: any create answer that is not 2xx or a clear rejection is
/// uncertain, and only pages created by this integration count when looking one up by «Deep Work id».
public final class NotionSource: TaskSource {
    /// Boards that review finished work: read as done, never written (the option may not exist).
    private static let reviewStatus = "En revisión"
    public static let version = "2022-06-28"
    public let workspace: String
    public var cursorKey: String { "notion/\(workspace)" }
    let token: String
    let databases: [NotionDatabaseMapping]
    let transport: TaskTransport
    let base = URL(string: "https://api.notion.com/v1/")!
    var botID: String?
    var relationTitles: [String: String] = [:]
    /// Database → its URL column for links («Enlace», «Link», «URL»), as its pages show it. Any other URL column is for something else.
    var linkColumns: [String: String] = [:]
    /// Databases whose project column is multi-select rather than select.
    var multiSelectProjects: Set<String> = []
    /// Databases whose project column is a relation, and known related page IDs by normalized title.
    var relationProjects: Set<String> = []
    var relationIDs: [String: [String: String]] = [:]
    /// Pages with more than one project.
    var severalProjects: Set<String> = []
    static let linkNames: Set<String> = ["enlace", "link", "url"]
    /// The people seen on the boards, by name: writing one needs the id, and `assignee` may be a name.
    var peopleIDs: [String: String] = [:]
    /// Archived pages leave query results without a trace, so a full read replaces the cache this often.
    let fullReadInterval: TimeInterval
    let now: () -> Date
    static let fullReadKey = "*full"

    public init(workspace: String, token: String, databases: [NotionDatabaseMapping], transport: TaskTransport = URLSessionTaskTransport(),
                fullReadInterval: TimeInterval = 15 * 60, now: @escaping () -> Date = Date.init) {
        self.workspace = workspace; self.token = token; self.databases = databases; self.transport = transport
        self.fullReadInterval = fullReadInterval; self.now = now
    }

    /// Every task of this workspace, also from a database no longer in organizer.json: the next full read then
    /// drops those, instead of keeping them beside the board that replaced it.
    public func handles(_ origin: TaskOrigin) -> Bool {
        if case let .notion(workspace, _) = origin { workspace == self.workspace } else { false }
    }

    public func keepsDates(_ origin: TaskOrigin) -> Bool { mapped(origin)?.dateProperty != nil }
    public func openStatus(_ origin: TaskOrigin) -> String? { mapped(origin)?.openValue }
    public func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool {
        mapped(origin).map { (label == TaskLabels.someday ? $0.somedayValue : label == TaskLabels.waiting ? $0.waitingValue : nil) != nil } ?? false
    }
    private func mapped(_ origin: TaskOrigin) -> NotionDatabaseMapping? {
        if case let .notion(_, database) = origin { mapping(database) } else { nil }
    }

    public func pull(cursor: String?) async throws -> TaskPull {
        var since = cursor.flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
        let lastFull = since[Self.fullReadKey].flatMap { ISO8601DateFormatter().date(from: $0) }
        let full = lastFull.map { now().timeIntervalSince($0) >= fullReadInterval } ?? true
        if full { since[Self.fullReadKey] = ISO8601DateFormatter().string(from: now()) }
        var items: [TaskItem] = [], removed: [String] = []
        for mapping in databases {
            var filter: [String: Any]?
            if !full, let last = since[mapping.databaseID] {
                filter = ["timestamp": "last_edited_time", "last_edited_time": ["on_or_after": last]]
            }
            for page in try await query(mapping, filter: filter) {
                guard let item = await item(page, mapping) else { continue }
                if item.version > since[mapping.databaseID] ?? "" { since[mapping.databaseID] = item.version }
                // Done, only his are of any use. One that somebody has just taken leaves at once, not at the next full read.
                let closed = (mapping.closedValues ?? []).contains(item.status ?? "")
                if closed || item.claim == .other || item.claim == .free && item.completed { removed.append(item.originID) } else { items.append(item) }
            }
        }
        // Archived pages leave query results: the periodic full read drops them (and the read before a write).
        return TaskPull(items: items, removed: removed, cursor: String(decoding: try JSONEncoder().encode(since), as: UTF8.self), replacesAll: full)
    }

    public func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? {
        guard case let .notion(_, database) = origin, let mapping = mapping(database) else { return nil }
        let (data, response) = try await transport.send(request("pages/\(originID)", "GET"))
        if response.statusCode == 404 { return nil }
        let page = try HTTP.json(HTTP.checked(data, response))
        return await item(page, mapping)
    }

    /// The page body as plain text, read when the task's card opens: one `GET blocks/{page}/children` (its first 100
    /// top-level blocks; nested ones are left out). Text blocks keep their words, list items a «• », «1. » or «☐ »/«☑ »
    /// mark; images, tables and other blocks are skipped. nil when the body has no text.
    public func notes(_ origin: TaskOrigin, originID: String) async throws -> String? {
        guard case let .notion(_, database) = origin, mapping(database) != nil else { return nil }
        let (data, response) = try await transport.send(request("blocks/\(originID)/children", "GET"))
        if response.statusCode == 404 { return nil }
        return Self.plainText(try HTTP.json(HTTP.checked(data, response))["results"] as? [[String: Any]] ?? [])
    }

    static func plainText(_ blocks: [[String: Any]]) -> String? {
        var lines: [String] = [], number = 0
        for block in blocks {
            guard let type = block["type"] as? String, let content = block[type] as? [String: Any],
                  let rich = content["rich_text"] as? [[String: Any]] else { number = 0; continue }
            let text = rich.compactMap { $0["plain_text"] as? String }.joined()
            number = type == "numbered_list_item" ? number + 1 : 0
            switch type {
            case "bulleted_list_item": lines.append("• " + text)
            case "numbered_list_item": lines.append("\(number). " + text)
            case "to_do": lines.append((content["checked"] as? Bool == true ? "☑ " : "☐ ") + text)
            default: lines.append(text)
            }
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    public func apply(_ write: TaskSourceWrite) async throws -> String? {
        guard case let .notion(_, database) = write.origin, let mapping = mapping(database) else {
            throw TaskSourceError.rejected(status: 0, message: "database not configured")
        }
        if case let .create(title, due, _, _, place, link, repeats) = write.change {
            if repeats != nil { throw TaskSourceError.rejected(status: 0, message: "no repite tareas: apúntala sin proyecto, o en Todoist") }
            return try await create(title, due, place, link, write.operationID, mapping) }
        guard let id = write.originID else { throw TaskSourceError.rejected(status: 0, message: "missing page") }
        let body: [String: Any]
        switch write.change {
        case .delete: body = ["archived": true]
        case .restore: body = ["archived": false]
        default: body = ["properties": try properties(write.change, mapping, current: write.current)]
        }
        let (data, response) = try await transport.send(request("pages/\(id)", "PATCH", body))
        if response.statusCode == 409 { throw TaskSourceError.retryable(status: 409, retryAfter: nil) }
        _ = try HTTP.checked(data, response)
        return id
    }

    public func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        let (data, response) = try await transport.send(request("pages/\(originID)", "PATCH", ["archived": true]))
        _ = try HTTP.checked(data, response)
    }

    /// Only pages created by this integration inside the operation window confirm a create; a copy made by hand
    /// carries the same «Deep Work id» but is another task.
    public func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? {
        guard case let .notion(_, database) = origin, let mapping = mapping(database) else { return nil }
        let bot = try await integrationID()
        let filter: [String: Any] = ["property": mapping.deepWorkIDProperty, "rich_text": ["equals": operationID]]
        let after = ISO8601DateFormatter().string(from: since)
        for page in try await query(mapping, filter: filter) {
            let creator = (page["created_by"] as? [String: Any])?["id"] as? String
            guard creator == bot, page["created_time"] as? String ?? "" >= after else { continue }
            return await item(page, mapping)
        }
        return nil
    }

    // MARK: Requests

    /// `place` is the value of the board's project property («Estudio»), written as a select, multi-select, or relation.
    /// Never creates a page without «Deep Work id» and never mutates the database schema implicitly: adding the column
    /// requires explicit authorization (`addDeepWorkID(for:)`).
    func create(_ title: String, _ due: TaskDue?, _ place: String?, _ link: String?, _ operationID: String, _ mapping: NotionDatabaseMapping) async throws -> String {
        var properties = try properties(.setTitle(title), mapping)
        properties.merge(try self.properties(.uncomplete, mapping)) { $1 }
        if let due { properties.merge(try self.properties(.setDue(due), mapping)) { $1 } }
        if let place, let property = mapping.projectProperty { properties[property] = try project(place, property, mapping) }
        properties[mapping.deepWorkIDProperty] = ["rich_text": [["text": ["content": operationID]]]]
        var body: [String: Any] = ["parent": ["database_id": mapping.databaseID]]
        if let link {
            // Its own column if the board already has one; otherwise the page's text, which every page has.
            let whole = !link.contains(where: \.isWhitespace)
            if whole, let column = linkColumns[mapping.databaseID] { properties[column] = ["url": link] }
            else {
                // The notes of a task that comes from another list have lines: a paragraph each, as long as Notion takes them.
                var lines = link.components(separatedBy: "\n")
                if lines.count > 100 { lines = lines.prefix(99) + [lines.dropFirst(99).joined(separator: "\n")] }
                body["children"] = lines.map { line -> [String: Any] in
                    var pieces: [[String: Any]] = [], left = Substring(line)
                    while !left.isEmpty {
                        let piece = String(left.prefix(1000)); left = left.dropFirst(1000)
                        var text: [String: Any] = ["content": piece]
                        if piece == line, line.lowercased().hasPrefix("http"), !line.contains(where: \.isWhitespace) { text["link"] = ["url": line] }
                        pieces.append(["type": "text", "text": text])
                    }
                    return ["object": "block", "type": "paragraph", "paragraph": ["rich_text": pieces]]
                }
            }
        }
        var triedMultiSelect = false, triedRelation = false
        while true {
            body["properties"] = properties
            let data: Data, response: HTTPURLResponse
            do { (data, response) = try await transport.send(request("pages", "POST", body)) }
            catch let error as TaskSourceError { if case .unsent = error { throw error }; throw TaskSourceError.uncertain(String(describing: error)) }
            catch { throw TaskSourceError.uncertain(String(describing: error)) }
            if response.statusCode == 400 {
                let message = HTTP.message(data)
                if !triedMultiSelect, let place, let property = mapping.projectProperty, !multiSelectProjects.contains(mapping.databaseID),
                   Self.expectsMultiSelect(message, named: property) {
                    triedMultiSelect = true
                    multiSelectProjects.insert(mapping.databaseID)
                    properties[property] = ["multi_select": [["name": place]]]
                    continue
                }
                if !triedRelation, let place, let property = mapping.projectProperty, !relationProjects.contains(mapping.databaseID),
                   Self.expectsRelation(message, named: property) {
                    triedRelation = true
                    relationProjects.insert(mapping.databaseID)
                    if let relatedID = relationIDs[mapping.databaseID]?[Self.key(place)] {
                        properties[property] = ["relation": [["id": relatedID]]]
                        continue
                    }
                }
                throw TaskSourceError.rejected(status: response.statusCode, message: message)
            }
            // A clear rejection (auth, missing database) did not create anything.
            if [401, 403, 404].contains(response.statusCode) { throw TaskSourceError.rejected(status: response.statusCode, message: HTTP.message(data)) }
            // Too many requests: it was not even looked at.
            if response.statusCode == 429 { _ = try HTTP.checked(data, response) }
            guard (200..<300).contains(response.statusCode),
                  let id = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] as? String else {
                throw TaskSourceError.uncertain("create answered \(response.statusCode)")
            }
            return id
        }
    }

    /// Explicitly adds the «Deep Work id» rich text column to a configured database (only called on explicit user action).
    /// Classifies HTTP errors properly through `HTTP.checked` (respecting 429 Retry-After, 401/403, 5xx).
    public func addDeepWorkID(for databaseID: String) async throws {
        guard let mapping = mapping(databaseID) else {
            throw TaskSourceError.rejected(status: 0, message: "database not configured")
        }
        let body: [String: Any] = ["properties": [mapping.deepWorkIDProperty: ["rich_text": [String: Any]()]]]
        let (data, response) = try await transport.send(request("databases/\(mapping.databaseID)", "PATCH", body))
        _ = try HTTP.checked(data, response)
    }

    /// The board's project property at `place`; empty: none.
    private func project(_ place: String, _ property: String, _ mapping: NotionDatabaseMapping) throws -> [String: Any] {
        if relationProjects.contains(mapping.databaseID) {
            if place.isEmpty { return ["relation": [[String: Any]]()] }
            guard let relatedID = relationIDs[mapping.databaseID]?[Self.key(place)] else {
                throw TaskSourceError.rejected(status: 400, message: "\(property) is expected to be relation.")
            }
            return ["relation": [["id": relatedID]]]
        }
        if multiSelectProjects.contains(mapping.databaseID) { return ["multi_select": place.isEmpty ? [[String: Any]]() : [["name": place]]] }
        return ["select": place.isEmpty ? NSNull() : ["name": place]]
    }

    static func isMissingProperty(_ message: String, named name: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("is not a property that exists") && lower.contains(name.lowercased())
    }

    static func expectsMultiSelect(_ message: String, named name: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("multi_select") && lower.contains(name.lowercased())
    }

    static func expectsRelation(_ message: String, named name: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("relation") && lower.contains(name.lowercased())
    }

    func query(_ mapping: NotionDatabaseMapping, filter: [String: Any]?) async throws -> [[String: Any]] {
        var pages: [[String: Any]] = [], cursor: String?
        repeat {
            var body: [String: Any] = ["page_size": 100, "sorts": [["timestamp": "last_edited_time", "direction": "ascending"]]]
            if let filter { body["filter"] = filter }
            if let cursor { body["start_cursor"] = cursor }
            let (data, response) = try await transport.send(request("databases/\(mapping.databaseID)/query", "POST", body))
            let object = try HTTP.json(HTTP.checked(data, response))
            pages += object["results"] as? [[String: Any]] ?? []
            cursor = object["has_more"] as? Bool == true ? object["next_cursor"] as? String : nil
        } while cursor != nil
        return pages
    }

    func integrationID() async throws -> String {
        if let botID { return botID }
        let (data, response) = try await transport.send(request("users/me", "GET"))
        guard let id = try HTTP.json(HTTP.checked(data, response))["id"] as? String else {
            throw TaskSourceError.rejected(status: 0, message: "integration id missing")
        }
        botID = id
        return id
    }

    func request(_ path: String, _ method: String, _ body: [String: Any]? = nil) -> URLRequest {
        HTTP.request(base.appendingPathComponent(path), method: method, token: token,
                     headers: ["Notion-Version": Self.version, "Content-Type": "application/json"], body: body.map(HTTP.body))
    }

    func mapping(_ database: String) -> NotionDatabaseMapping? {
        databases.first { Self.normalized($0.databaseID) == Self.normalized(database) }
    }

    static func normalized(_ id: String) -> String { id.replacingOccurrences(of: "-", with: "").lowercased() }

    // MARK: Properties

    func properties(_ change: TaskChange, _ mapping: NotionDatabaseMapping, current: TaskItem? = nil) throws -> [String: Any] {
        func status(_ name: String) -> [String: Any] { [mapping.statusProperty: [mapping.statusKind.rawValue: ["name": name]]] }
        switch change {
        case .complete: return status(mapping.doneValue)
        case .uncomplete: return status(mapping.openValue)
        case let .setTitle(title): return [mapping.titleProperty: ["title": [["text": ["content": title]]]]]
        case let .setDue(due):
            guard let property = mapping.dateProperty else { throw TaskSourceError.rejected(status: 0, message: "no date property") }
            guard let due else { return [property: ["date": NSNull()]] }
            var date: [String: Any] = ["start": due.date]
            if let time = due.time { date = ["start": "\(due.date)T\(time):00", "time_zone": TimeZone.current.identifier] }
            return [property: ["date": date]]
        case let .setEstimate(minutes):
            guard let property = mapping.estimateProperty else { throw TaskSourceError.rejected(status: 0, message: "no estimate property") }
            return [property: ["number": minutes.map { $0 as Any } ?? NSNull()]]
        case let .setPriority(value):
            guard let property = mapping.priorityProperty else { throw TaskSourceError.rejected(status: 0, message: "no priority property") }
            return [property: ["select": ["name": "P\(value)"]]]
        case let .setLabel(label, add):
            let value = label == TaskLabels.someday ? mapping.somedayValue : label == TaskLabels.waiting ? mapping.waitingValue : nil
            guard let value else { throw TaskSourceError.rejected(status: 0, message: "label not mapped in Notion") }
            return status(add ? value : mapping.openValue)
        case let .setStatus(name): return status(name)
        case .take:
            guard let property = mapping.assigneeProperty, let person = personID(mapping) else {
                throw TaskSourceError.rejected(status: 0, message: "no sé quién eres en este tablero: ábrela allí")
            }
            // From the Backlog it goes to «Por hacer»: taking it is deciding to do it.
            let opens = mapping.somedayValue != nil && current?.status == mapping.somedayValue
            return [property: ["people": [["object": "user", "id": person]]]].merging(opens ? status(mapping.openValue) : [:]) { $1 }
        case let .leave(name):
            guard let property = mapping.assigneeProperty else { throw TaskSourceError.rejected(status: 0, message: "no person property") }
            return [property: ["people": [[String: Any]]()]].merging(name.flatMap { $0.isEmpty ? nil : status($0) } ?? [:]) { $1 }
        case let .move(_, place):
            guard let property = mapping.projectProperty else { throw TaskSourceError.rejected(status: 0, message: "no project property") }
            // Only the first is read: writing one would lose the others, also when undone.
            if let id = current?.originID, severalProjects.contains(id) { throw TaskSourceError.rejected(status: 0, message: "tiene varios proyectos") }
            return [property: try project(place ?? "", property, mapping)]
        case .create, .delete, .restore: throw TaskSourceError.rejected(status: 0, message: "not a property change")
        }
    }

    func item(_ page: [String: Any], _ mapping: NotionDatabaseMapping) async -> TaskItem? {
        guard let id = page["id"] as? String, page["archived"] as? Bool != true, page["in_trash"] as? Bool != true else { return nil }
        let properties = page["properties"] as? [String: [String: Any]] ?? [:]
        let title = (properties[mapping.titleProperty]?["title"] as? [[String: Any]] ?? []).compactMap { $0["plain_text"] as? String }.joined()
        let status = ((properties[mapping.statusProperty]?[mapping.statusKind.rawValue] as? [String: Any])?["name"] as? String) ?? ""
        var labels: [String] = []
        if status == mapping.somedayValue { labels.append(TaskLabels.someday) }
        if status == mapping.waitingValue { labels.append(TaskLabels.waiting) }
        let start = mapping.dateProperty.flatMap { (properties[$0]?["date"] as? [String: Any])?["start"] as? String }
        let estimate = mapping.estimateProperty.flatMap { properties[$0]?["number"] as? Double }.map { Int($0) }
        let priority = mapping.priorityProperty.flatMap { ((properties[$0]?["select"] as? [String: Any])?["name"] as? String) }
            .flatMap { Int($0.uppercased().replacingOccurrences(of: "P", with: "")) }.flatMap { (1...4).contains($0) ? $0 : nil } ?? 4
        var task = TaskItem(origin: .notion(workspace: workspace, database: mapping.databaseID), originID: id, title: title,
                        project: await project(properties, mapping), priority: priority, labels: labels,
                        due: start.map { TaskDue(date: String($0.prefix(10)), time: $0.count > 10 ? String($0.dropFirst(11).prefix(5)) : nil) },
                        estimateMinutes: estimate, completed: status == mapping.doneValue || Self.key(status) == Self.key(Self.reviewStatus),
                        status: status,
                        version: page["last_edited_time"] as? String ?? "", url: page["url"] as? String ?? "")
        if let column = properties.first(where: { $0.value["type"] as? String == "url" && Self.linkNames.contains(Self.key($0.key)) })?.key {
            linkColumns[mapping.databaseID] = column
            task.keptLink = (properties[column]?["url"] as? String).flatMap { TaskLink.first(in: $0) }
        }
        task.claim = claim(page, mapping)
        let several = mapping.projectProperty.flatMap { properties[$0] }.map { max(($0["multi_select"] as? [Any])?.count ?? 0, ($0["relation"] as? [Any])?.count ?? 0) > 1 } ?? false
        if several { severalProjects.insert(id) } else { severalProjects.remove(id) }
        // Notion keeps no completion time: a done page's last edit is the closest one.
        if task.completed { task.completedAt = task.version.isEmpty ? nil : task.version }
        return task
    }

    /// Whose `page` is. nil: the configured person's, assigned to them (by name or id), or unassigned and created
    /// from Deep Work (it carries a «Deep Work id»).
    func claim(_ page: [String: Any], _ mapping: NotionDatabaseMapping) -> TaskClaim? {
        guard let property = mapping.assigneeProperty, let wanted = mapping.assignee.map(Self.key), !wanted.isEmpty else { return nil }
        let properties = page["properties"] as? [String: [String: Any]] ?? [:]
        let people = properties[property]?["people"] as? [[String: Any]] ?? []
        for person in people { if let id = person["id"] as? String { peopleIDs[Self.key(id)] = id; if let name = person["name"] as? String { peopleIDs[Self.key(name)] = id } } }
        if people.contains(where: { person in [person["name"], person["id"]].contains { ($0 as? String).map(Self.key) == wanted } }) { return nil }
        let ownID = (properties[mapping.deepWorkIDProperty]?["rich_text"] as? [[String: Any]] ?? []).compactMap { $0["plain_text"] as? String }.joined()
        return !people.isEmpty ? .other : ownID.isEmpty ? .free : nil
    }
    private func personID(_ mapping: NotionDatabaseMapping) -> String? {
        guard let wanted = mapping.assignee.map(Self.key), !wanted.isEmpty else { return nil }
        // As Notion writes its ids, 32 hexadecimal digits; anything else is a name.
        return wanted.count == 32 && wanted.allSatisfy(\.isHexDigit) ? mapping.assignee : peopleIDs[wanted]
    }
    /// Case, accents and dashes do not matter: «Óscar Román» matches «oscar roman».
    static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    func project(_ properties: [String: [String: Any]], _ mapping: NotionDatabaseMapping) async -> String {
        guard let name = mapping.projectProperty, let property = properties[name] else { return "" }
        if let select = property["select"] as? [String: Any] { return select["name"] as? String ?? "" }
        if let values = property["multi_select"] as? [[String: Any]] {
            multiSelectProjects.insert(mapping.databaseID)
            return values.first?["name"] as? String ?? ""
        }
        guard let related = (property["relation"] as? [[String: Any]])?.first?["id"] as? String else { return "" }
        relationProjects.insert(mapping.databaseID)
        if let known = relationTitles[related] {
            if !known.isEmpty { relationIDs[mapping.databaseID, default: [:]][Self.key(known)] = related }
            return known
        }
        guard let (data, response) = try? await transport.send(request("pages/\(related)", "GET")),
              let page = try? HTTP.json(HTTP.checked(data, response)) else { return "" }
        let title = (page["properties"] as? [String: [String: Any]] ?? [:]).values
            .compactMap { $0["title"] as? [[String: Any]] }.first?.compactMap { $0["plain_text"] as? String }.joined() ?? ""
        relationTitles[related] = title
        if !title.isEmpty { relationIDs[mapping.databaseID, default: [:]][Self.key(title)] = related }
        return title
    }
}

/// Notion workspaces taken out of organizer.json: every read is an empty full read, so their cached tasks leave at
/// the next refresh instead of staying beside the boards that replaced them. Nothing is sent to Notion.
public final class RetiredNotionSource: TaskSource {
    public let cursorKey = "notion/*retired"
    let active: Set<String>

    /// `active`: the workspaces still listed in organizer.json, which keep their own source.
    public init(active: [String]) { self.active = Set(active) }

    public func handles(_ origin: TaskOrigin) -> Bool {
        if case let .notion(workspace, _) = origin { !active.contains(workspace) } else { false }
    }
    public func pull(cursor: String?) async throws -> TaskPull { TaskPull(items: [], cursor: "", replacesAll: true) }
    public func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { nil }
    public func apply(_ write: TaskSourceWrite) async throws -> String? {
        throw TaskSourceError.rejected(status: 0, message: "workspace no longer configured")
    }
    public func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        throw TaskSourceError.rejected(status: 0, message: "workspace no longer configured")
    }
    public func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }
}
