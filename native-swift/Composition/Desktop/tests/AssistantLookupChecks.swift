import Foundation
import TasksAdapter
import DeepWorkMCP
@testable import DesktopComposition

/// The assistant's lookups against a database with T3's real table names and a stubbed Notion: bounded, read-only,
/// subagents and deleted threads left out, and no argument can change the SQL.
func assistantLookupChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let database = root.appendingPathComponent("statev2.sqlite")
    try? FileManager.default.removeItem(at: database)
    func message(_ id: String, _ thread: String, _ role: String, _ at: String, _ text: String, by: String? = "user") -> String {
        let payload = String(data: try! JSONSerialization.data(withJSONObject: by.map { ["text": text, "createdBy": $0] } ?? ["text": text]), encoding: .utf8)!
        return "INSERT INTO orchestration_v2_projection_messages VALUES ('\(id)', '\(thread)', '\(role)', '\(at)', '\(payload.replacingOccurrences(of: "'", with: "''"))');"
    }
    let long = String(repeating: "x", count: 3_000)
    let script = [
        "CREATE TABLE projection_projects (project_id TEXT PRIMARY KEY, title TEXT NOT NULL);",
        "CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT PRIMARY KEY, project_id TEXT NOT NULL, title TEXT NOT NULL, deleted_at TEXT, payload_json TEXT NOT NULL);",
        "CREATE TABLE orchestration_v2_projection_messages (message_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, role TEXT NOT NULL, created_at TEXT NOT NULL, payload_json TEXT NOT NULL);",
        "INSERT INTO projection_projects VALUES ('p-cm', 'CutMax'), ('p-dw', 'Deep Work');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('mcp:launch:daily', 'p-cm', 'Daily CutMax: tareas', NULL, '{\"settledAt\":\"2026-11-16T09:00:00Z\"}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('dw', 'p-dw', 'Panel de IA', NULL, '{}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('old', 'p-dw', 'Hilo viejo', NULL, '{}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('sub', 'p-cm', 'Subagente', NULL, '{\"lineage\":{\"relationshipToParent\":\"subagent\"}}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('gone', 'p-cm', 'Borrado', '2026-11-15T00:00:00Z', '{}');",
        message("d1", "mcp:launch:daily", "user", "2026-11-16T08:40:00.000Z", "Apunta lo de la Daily: revisar el login y la factura de O'Brien"),
        message("d2", "mcp:launch:daily", "assistant", "2026-11-16T08:41:00.000Z", "Hecho: dos tareas en Notion. " + long, by: nil),
        message("d3", "mcp:launch:daily", "user", "2026-11-16T08:42:00.000Z", "Encargo de otro agente sobre la daily", by: "agent"),
        message("w1", "dw", "user", "2026-11-16T10:00:00.000Z", "Quiero que la IA lea T3"),
        message("w2", "dw", "assistant", "2026-11-16T10:01:00.000Z", "   ", by: nil),
        message("o1", "old", "user", "2026-11-01T10:00:00.000Z", "La daily de hace semanas"),
        message("s1", "sub", "user", "2026-11-16T09:30:00.000Z", "Daily del subagente", by: nil),
        message("g1", "gone", "user", "2026-11-16T09:40:00.000Z", "Daily borrada"),
    ].joined(separator: "\n")
    let create = Process()
    create.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    create.arguments = [database.path, script]
    try create.run(); create.waitUntilExit()
    try check("lookup fixture database builds", create.terminationStatus == 0)
    let before = try Data(contentsOf: database)

    let madrid = TimeZone(identifier: "Europe/Madrid")!
    let now = ISO8601DateFormatter().date(from: "2026-11-16T11:00:00Z")!
    let transport = LookupTransport()
    func lookups(_ meetings: Result<NotionMeetingReader, AssistantLookups.LookupProblem>) -> AssistantLookups {
        AssistantLookups(t3: T3WorkReader(database: database), meetings: { meetings }, timeZone: madrid, now: { now })
    }
    let reader = NotionMeetingReader(token: "t", databaseID: "reuniones", transport: transport)
    let subject = lookups(.success(reader))
    func ask(_ lookup: MCPLookup, _ using: AssistantLookups? = nil) -> MCPLookupAnswer {
        let box = AnswerBox(), done = DispatchSemaphore(value: 0), lookups = using ?? subject
        Task.detached { box.value = await lookups.answer(lookup); done.signal() }
        done.wait()
        return box.value!
    }
    func json(_ answer: MCPLookupAnswer) -> [String: Any] {
        guard case let .json(data) = answer else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    let recent = json(ask(.threads(days: 2, project: nil)))["threads"] as? [[String: Any]] ?? []
    try check("recent threads: live, non-subagent, newest first, within the days asked",
              recent.compactMap { $0["title"] as? String } == ["Panel de IA", "Daily CutMax: tareas"])
    try check("a thread says when it moved last (local time), how often Ángel wrote and whether it is completed",
              recent.last?["lastActivity"] as? String == "2026-11-16T09:42:00+01:00" && recent.last?["messagesByAngel"] as? Int == 1
              && recent.last?["completed"] as? Bool == true && recent.first?["completed"] as? Bool == false && recent.last?["id"] as? String == "mcp:launch:daily")
    let byProject = json(ask(.threads(days: 30, project: "cutmax")))["threads"] as? [[String: Any]] ?? []
    try check("the project filter ignores case", byProject.compactMap { $0["title"] as? String } == ["Daily CutMax: tareas"])

    let found = json(ask(.search(text: "DAILY", days: 14)))
    let threads = found["threads"] as? [[String: Any]] ?? []
    let matches = threads.first?["matches"] as? [[String: Any]] ?? []
    try check("search finds the text in any case, newest first, grouped by thread, without subagents, deleted or older threads",
              threads.compactMap { $0["title"] as? String } == ["Daily CutMax: tareas"] && matches.count == 2)
    try check("search snippets say who wrote them (another agent's message is not Ángel's) and keep the match",
              matches.last?["author"] as? String == "Ángel" && (matches.last?["snippet"] as? String)?.contains("Daily: revisar el login") == true
              && matches.first?["author"] as? String == "otro agente")
    let quoted = json(ask(.search(text: "O'Brien", days: 14)))["threads"] as? [[String: Any]] ?? []
    try check("a quote in the search text is data, not SQL", quoted.count == 1)
    let injected = ask(.search(text: "x') > 0 OR 1=1 --", days: 14))
    try check("an injection attempt finds nothing", (json(injected)["threads"] as? [[String: Any]])?.isEmpty == true)
    try check("the snippet is cut around the match", AssistantLookups.snippet(String(repeating: "a ", count: 400) + "Daily" + String(repeating: " b", count: 400),
                                                                              around: "daily").count < 2 * AssistantLookups.snippetRadius + 20)

    let read = json(ask(.thread(id: "mcp:launch:daily", messages: 12)))
    let messages = read["messages"] as? [[String: Any]] ?? []
    try check("a thread reads oldest first with authors: Ángel, the agent and another agent's message",
              read["title"] as? String == "Daily CutMax: tareas" && read["project"] as? String == "CutMax"
              && messages.compactMap { $0["author"] as? String } == ["Ángel", "agente", "otro agente"])
    try check("long messages are cut", (messages[1]["text"] as? String)?.count == AssistantLookups.messageCharacters + 1)
    let latest = json(ask(.thread(id: "mcp:launch:daily", messages: 1)))["messages"] as? [[String: Any]] ?? []
    try check("messages keeps the latest ones", latest.count == 1 && latest.first?["author"] as? String == "otro agente")
    let blanks = json(ask(.thread(id: "dw", messages: 12)))["messages"] as? [[String: Any]] ?? []
    try check("empty messages are left out", blanks.count == 1)
    try check("an unknown or deleted thread is a clear failure", ask(.thread(id: "gone", messages: 5)) == .unavailable("T3 Code: no existe ese hilo (usa un id de t3_threads o t3_search).")
              && ask(.thread(id: "x' OR '1'='1", messages: 5)) == .unavailable("T3 Code: no existe ese hilo (usa un id de t3_threads o t3_search)."))
    let missing = AssistantLookups(t3: T3WorkReader(database: root.appendingPathComponent("none.sqlite")), meetings: { .success(reader) },
                                   timeZone: madrid, now: { now })
    try check("without T3 the lookup says so", ask(.threads(days: 2, project: nil), missing) == .unavailable("T3 Code no está instalado en este Mac."))

    let notes = json(ask(.meetings(from: MCPDate("2026-11-09")!, to: MCPDate("2026-11-16")!)))
    let meeting = (notes["meetings"] as? [[String: Any]])?.first
    try check("meetings come from Notion with title, day and text",
              meeting?["title"] as? String == "Daily — CutMax" && meeting?["day"] as? String == "2026-11-16"
              && meeting?["text"] as? String == "- Revisar el login" && notes["from"] as? String == "2026-11-09")
    let range = ((transport.requests.first?["filter"] as? [String: Any])?["and"] as? [[String: Any]])?
        .compactMap { ($0["date"] as? [String: String])?.values.first }
    try check("the meetings query asks for exactly the days requested, at most 8", range == ["2026-11-09", "2026-11-16"]
              && transport.requests.first?["page_size"] as? Int == AssistantLookups.meetingLimit)
    try check("Notion is only read", transport.methods.allSatisfy { $0 == "GET" || $0 == "POST" } && transport.posts.allSatisfy { $0.hasSuffix("/query") })
    let off = lookups(.failure(.init(message: "Reuniones de Notion: no están configuradas en Deep Work.")))
    try check("unconfigured meetings say so", ask(.meetings(from: MCPDate("2026-11-09")!, to: MCPDate("2026-11-16")!), off)
              == .unavailable("Reuniones de Notion: no están configuradas en Deep Work."))
    transport.status = 404
    try check("a Notion refusal is explained", ask(.meetings(from: MCPDate("2026-11-09")!, to: MCPDate("2026-11-16")!))
              == .unavailable("Reuniones de Notion: la conexión no tiene acceso a «Reuniones»."))
    try check("T3's database is never written", try Data(contentsOf: database) == before)
}

private final class AnswerBox: @unchecked Sendable { var value: MCPLookupAnswer? }

/// Notion stub: one meeting with one bullet; records what was asked.
private final class LookupTransport: TaskTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [[String: Any]] = [], verbs: [String] = [], posted: [String] = []
    var status = 200
    var requests: [[String: Any]] { lock.lock(); defer { lock.unlock() }; return bodies }
    var methods: [String] { lock.lock(); defer { lock.unlock() }; return verbs }
    var posts: [String] { lock.lock(); defer { lock.unlock() }; return posted }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        lock.lock()
        verbs.append(request.httpMethod ?? "")
        if request.httpMethod == "POST" { posted.append(path) }
        if let body = request.httpBody, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] { bodies.append(object) }
        let code = status
        lock.unlock()
        var object: [String: Any] = ["object": "error", "message": "no"]
        if code == 200, path.hasSuffix("/databases/reuniones/query") {
            object = ["results": [["id": "m1", "properties": ["Nombre": ["type": "title", "title": [["plain_text": "Daily — CutMax"]]],
                                                               "Fecha": ["type": "date", "date": ["start": "2026-11-16"]]]]], "has_more": false]
        } else if code == 200, path.hasSuffix("/blocks/m1/children") {
            object = ["results": [["id": "b1", "type": "bulleted_list_item", "has_children": false,
                                   "bulleted_list_item": ["rich_text": [["plain_text": "Revisar el login"]]]]], "has_more": false]
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        return (try JSONSerialization.data(withJSONObject: object), response)
    }
}
