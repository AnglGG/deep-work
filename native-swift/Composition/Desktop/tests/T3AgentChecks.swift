import Foundation
@testable import DesktopComposition
import TasksUI

/// T3's real tables with turns, visits and messages: what «En marcha», the notch and the review read.
func t3AgentChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let database = root.appendingPathComponent("statev2.sqlite")
    try? FileManager.default.removeItem(at: database)
    func thread(_ id: String, _ project: String, _ title: String, deleted: String? = nil, archived: String? = nil, _ payload: String = "{}") -> String {
        "INSERT INTO orchestration_v2_projection_threads VALUES ('\(id)', '\(project)', '\(title)', \(deleted.map { "'\($0)'" } ?? "NULL"), \(archived.map { "'\($0)'" } ?? "NULL"), '\(payload)');"
    }
    func turn(_ thread: String, _ status: String, _ start: String, _ end: String?) -> String {
        "INSERT INTO orchestration_v2_projection_provider_turns VALUES ('\(thread)', '\(status)', '\(start)', \(end.map { "'\($0)'" } ?? "NULL"));"
    }
    func message(_ id: String, _ thread: String, _ at: String, by: String? = "user", role: String = "user") -> String {
        let payload = by.map { "{\"createdBy\":\"\($0)\"}" } ?? "{}"
        return "INSERT INTO orchestration_v2_projection_messages VALUES ('\(id)', '\(thread)', '\(role)', '\(at)', '\(payload)');"
    }
    let script = [
        "CREATE TABLE projection_projects (project_id TEXT PRIMARY KEY, title TEXT NOT NULL, workspace_root TEXT NOT NULL, deleted_at TEXT);",
        "CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT PRIMARY KEY, project_id TEXT NOT NULL, title TEXT NOT NULL, deleted_at TEXT, archived_at TEXT, payload_json TEXT NOT NULL);",
        "CREATE TABLE orchestration_v2_projection_provider_turns (thread_id TEXT NOT NULL, status TEXT NOT NULL, started_at TEXT, completed_at TEXT);",
        "CREATE TABLE orchestration_v2_projection_messages (message_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, role TEXT NOT NULL, created_at TEXT NOT NULL, payload_json TEXT NOT NULL);",
        "INSERT INTO projection_projects VALUES ('p-budgy', 'Budgy', '/Users/a/Developer/t3-workspaces/budgy', NULL);",
        "INSERT INTO projection_projects VALUES ('p-budky', 'Budky', '/Users/a/Developer/t3-workspaces/budgy/repos/budky', NULL);",
        "INSERT INTO projection_projects VALUES ('p-videos', 'Budky · Vídeos', '/Users/a/Developer/creator-kit', NULL);",
        "INSERT INTO projection_projects VALUES ('p-old', 'Viejo', '/x', '2026-01-01T00:00:00Z');",
        thread("work", "p-budgy", "Presupuestos compartidos"),
        thread("done", "p-videos", "Vídeo v3", "{\"lastVisitedAt\":\"2026-11-10T09:00:00.000Z\"}"),
        thread("seen", "p-budgy", "Visto", "{\"lastVisitedAt\":\"2026-11-10T11:00:00.000Z\"}"),
        thread("sub", "p-budgy", "Subagente", "{\"lineage\":{\"relationshipToParent\":\"subagent\"}}"),
        thread("gone", "p-budgy", "Borrado", deleted: "2026-11-10T00:00:00Z"),
        thread("old", "p-budgy", "Sin turnos en rango"),
        thread("talk", "p-budky", "Solo mensajes"),
        thread("eve", "p-budgy", "Espera desde el domingo"),
        thread("launched", "p-budgy", "Traspaso lanzado por un agente", "{\"lineage\":{\"rootThreadId\":\"mcp:launch:x\"}}"),
        turn("launched", "completed", "2026-11-10T09:30:00.000Z", "2026-11-10T10:00:00.000Z"),
        message("m8", "launched", "2026-11-10T09:29:00.000Z", by: "agent"),
        // Ángel wrote in «seen» long before the range: it is his, though no message of his is read.
        message("m7", "seen", "2026-11-01T09:00:00.000Z"),
        turn("eve", "completed", "2026-11-09T20:00:00.000Z", "2026-11-09T21:00:00.000Z"),
        message("m5", "talk", "2026-11-10T10:30:00.000Z"),
        message("m6", "eve", "2026-11-10T08:00:00.000Z"),
        turn("work", "completed", "2026-11-10T08:00:00.000Z", "2026-11-10T08:30:00.000Z"),
        turn("work", "running", "2026-11-10T11:30:00.000Z", nil),
        turn("done", "completed", "2026-11-10T09:30:00.000Z", "2026-11-10T10:00:00.000Z"),
        turn("seen", "failed", "2026-11-10T10:00:00.000Z", "2026-11-10T10:40:00.000Z"),
        turn("sub", "completed", "2026-11-10T09:00:00.000Z", "2026-11-10T09:10:00.000Z"),
        turn("gone", "completed", "2026-11-10T09:00:00.000Z", "2026-11-10T09:10:00.000Z"),
        turn("old", "completed", "2026-11-05T09:00:00.000Z", "2026-11-05T09:10:00.000Z"),
        message("m1", "work", "2026-11-10T09:05:00.000Z"),
        message("m2", "work", "2026-11-10T09:06:00.000Z", by: "agent"),
        message("m3", "work", "2026-11-10T09:07:00.000Z", by: nil, role: "assistant"),
        message("m4", "done", "2026-11-09T09:00:00.000Z"),
    ].joined(separator: "\n")
    let create = Process()
    create.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    create.arguments = [database.path, script]
    try create.run(); create.waitUntilExit()
    try check("T3 agents fixture database builds", create.terminationStatus == 0)

    let iso = ISO8601DateFormatter()
    func at(_ text: String) -> Date { iso.date(from: text)! }
    let reader = T3AgentReader(T3WorkReader(database: database))
    guard case let .success(read) = reader.read(from: at("2026-11-10T00:00:00Z"), to: at("2026-11-11T00:00:00Z")) else {
        try check("T3 agents reader reads the database", false); return
    }
    let byID = Dictionary(uniqueKeysWithValues: read.threads.map { ($0.id, $0) })
    try check("T3 agents: live threads with turns in range only (no subagents, deleted or out of range)",
              Set(byID.keys) == ["work", "done", "seen", "talk", "eve", "launched"])
    try check("T3 agents: a thread is Ángel's when he wrote in it once, ever; one with only an agent's messages is not",
              byID["launched"]?.owned == false && byID["launched"]?.mine.isEmpty == true
              && byID["seen"]?.owned == true && byID["seen"]?.mine.isEmpty == true && byID["done"]?.owned == true)
    try check("T3 agents: a thread where Ángel only wrote (no turn) is read, for «Varios proyectos»",
              byID["talk"]?.turns.isEmpty == true && byID["talk"]?.mine == [at("2026-11-10T10:30:00Z")])
    try check("T3 agents: a wait that began before the range is rebuilt and clipped to it",
              OrganizerAgents.waits(byID["eve"]!).compactMap { $0.intersection(with: DateInterval(start: at("2026-11-10T00:00:00Z"), end: at("2026-11-11T00:00:00Z"))) }
              == [DateInterval(start: at("2026-11-10T00:00:00Z"), end: at("2026-11-10T08:00:00Z"))])
    try check("T3 agents: turns in order with their status; Ángel's own messages only, from the start of the range",
              byID["work"]?.turns.map(\.status) == ["completed", "running"] && byID["work"]?.turns.last?.end == nil
              && byID["work"]?.mine == [at("2026-11-10T09:05:00Z")] && byID["done"]?.mine == [at("2026-11-09T09:00:00Z")])
    try check("T3 agents: visits and every live project (title → folder)",
              byID["done"]?.visited == at("2026-11-10T09:00:00Z") && read.projects.count == 3 && read.projects["Budky"]?.hasSuffix("budgy/repos/budky") == true)

    // States: a recent running turn works; a result after the last visit is unseen; one seen before it is not.
    let now = at("2026-11-10T12:00:00Z")
    try check("Agent state: running turn → «Agente trabajando» since its start",
              OrganizerAgents.state(byID["work"]!, now: now).map { $0.state == .working && $0.since == at("2026-11-10T11:30:00Z") } == true)
    try check("Agent state: a turn ended after the last visit → «Terminó, sin abrir»",
              OrganizerAgents.state(byID["done"]!, now: now).map { $0.state == .finished } == true)
    try check("Agent state: ended before the last visit → nothing", OrganizerAgents.state(byID["seen"]!, now: now) == nil)
    var failed = byID["seen"]!; failed.visited = nil
    try check("Agent state: a failed turn never opened → «Falló, sin abrir»", OrganizerAgents.state(failed, now: now).map { $0.state == .failed } == true)
    var settled = byID["done"]!; settled.settled = now
    var snoozed = byID["done"]!; snoozed.snoozed = now.addingTimeInterval(3600)
    var archived = byID["done"]!; archived.archived = true
    var answered = byID["done"]!; answered.mine = [at("2026-11-10T10:05:00Z")]
    try check("Agent state: settled, snoozed, archived or answered threads are not «sin abrir»",
              [settled, snoozed, archived, answered].allSatisfy { OrganizerAgents.state($0, now: now) == nil })
    try check("Agent state: «sin abrir» only for the last day", OrganizerAgents.state(byID["done"]!, now: now.addingTimeInterval(25 * 3600)) == nil)
    var working = byID["launched"]!; working.turns.append(.init(start: at("2026-11-10T11:50:00Z"), end: nil, status: "running"))
    try check("Agent state: a thread an agent launched is neither «Terminó, sin abrir» nor «Agente trabajando»",
              OrganizerAgents.state(byID["launched"]!, now: now) == nil && OrganizerAgents.state(working, now: now) == nil
              && OrganizerAgents.waits(byID["launched"]!).isEmpty)
    var cancelled = byID["done"]!; cancelled.turns.append(.init(start: at("2026-11-10T10:10:00Z"), end: at("2026-11-10T10:12:00Z"), status: "interrupted"))
    try check("Agent state: a cancelled or interrupted last turn never counts", OrganizerAgents.state(cancelled, now: now) == nil)
    try check("Agent state: a running turn older than 12 h is an orphan, not work",
              OrganizerAgents.state(byID["work"]!, now: now.addingTimeInterval(13 * 3600)) == nil
              && OrganizerAgents.spans(byID["work"]!, now: now.addingTimeInterval(13 * 3600)).count == 1)
    var orphan = byID["work"]!; orphan.turns.insert(.init(start: at("2026-11-10T07:00:00Z"), end: nil, status: "running"), at: 0)
    try check("Agent spans: a running turn that is not the latest is ignored; the latest runs until now",
              OrganizerAgents.spans(orphan, now: now) == [DateInterval(start: at("2026-11-10T08:00:00Z"), end: at("2026-11-10T08:30:00Z")),
                                                          DateInterval(start: at("2026-11-10T11:30:00Z"), end: now)]
              && OrganizerAgents.minutes(OrganizerAgents.spans(orphan, now: now), in: DateInterval(start: at("2026-11-10T00:00:00Z"), end: now)) == 60)
    // Waits: from a turn's end to Ángel's next message, unless another turn started in between.
    try check("Agent waits: end of a turn to Ángel's next message", OrganizerAgents.waits(byID["work"]!) == [DateInterval(start: at("2026-11-10T08:30:00Z"), end: at("2026-11-10T09:05:00Z"))])
    var between = byID["work"]!; between.turns.insert(.init(start: at("2026-11-10T08:50:00Z"), end: at("2026-11-10T08:55:00Z"), status: "completed"), at: 1)
    try check("Agent waits: a turn started in between (another prompt) cuts it; unanswered threads wait for nothing",
              OrganizerAgents.waits(between) == [DateInterval(start: at("2026-11-10T08:55:00Z"), end: at("2026-11-10T09:05:00Z"))]
              && OrganizerAgents.waits(byID["done"]!).isEmpty)

    // Nights: the wait does not count while Ángel wrote nowhere for 3 h or more.
    var night = byID["work"]!
    night.turns = [.init(start: at("2026-11-10T01:00:00Z"), end: at("2026-11-10T02:00:00Z"), status: "completed")]
    night.mine = [at("2026-11-10T00:50:00Z"), at("2026-11-10T08:30:00Z")]
    var elsewhere = byID["talk"]!; elsewhere.mine = [at("2026-11-10T01:30:00Z"), at("2026-11-10T08:00:00Z"), at("2026-11-10T08:10:00Z")]
    let silences = OrganizerAgents.silences([night, elsewhere])
    try check("Agent waits: Ángel's silences of 3 h or more, across threads",
              silences == [DateInterval(start: at("2026-11-10T01:30:00Z"), end: at("2026-11-10T08:00:00Z"))])
    try check("Agent waits: a night with no messages is cut out; the minutes he was around still count",
              OrganizerAgents.waits(night, silences: silences) == [DateInterval(start: at("2026-11-10T08:00:00Z"), end: at("2026-11-10T08:30:00Z"))]
              && OrganizerAgents.waits(byID["work"]!, silences: silences) == OrganizerAgents.waits(byID["work"]!))
    try check("Agent waits: a 2 h pause is not a silence", OrganizerAgents.silences([answered]).isEmpty
              && OrganizerAgents.silences([{ var t = night; t.mine = [at("2026-11-10T01:00:00Z"), at("2026-11-10T03:00:00Z")]; return t }()]).isEmpty)

    // No sqlite3 while T3 wrote nothing and the last read covers the range.
    let stamp = reader.stamp()
    try check("T3 stamp: same while nothing writes", stamp != nil && reader.stamp() == stamp)
    let write = Process()
    write.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    write.arguments = [database.path, "INSERT INTO orchestration_v2_projection_messages VALUES ('m9', 'done', 'user', '2026-11-10T11:00:00.000Z', '{}');"]
    try write.run(); write.waitUntilExit()
    try check("T3 stamp: changes when T3 writes", reader.stamp() != stamp)
    let last = OrganizerAgents.Read(stamp: "s", start: at("2026-11-09T12:00:00Z"), end: at("2026-11-11T00:00:00Z"))
    try check("Agents read: skipped when the stamp is the same and the range is inside the last one",
              OrganizerAgents.unchanged(last, stamp: "s", start: at("2026-11-09T12:01:00Z"), end: at("2026-11-11T00:00:00Z")))
    try check("Agents read: read again after a write, for a wider range, or without a stamp or a last read",
              !OrganizerAgents.unchanged(last, stamp: "t", start: at("2026-11-09T12:01:00Z"), end: at("2026-11-11T00:00:00Z"))
              && !OrganizerAgents.unchanged(last, stamp: "s", start: at("2026-11-01T00:00:00Z"), end: at("2026-11-11T00:00:00Z"))
              && !OrganizerAgents.unchanged(last, stamp: "s", start: at("2026-11-10T00:00:00Z"), end: at("2026-11-12T00:00:00Z"))
              && !OrganizerAgents.unchanged(last, stamp: nil, start: last.start, end: last.end)
              && !OrganizerAgents.unchanged(nil, stamp: "s", start: last.start, end: last.end))

    // Projects by fixed rules: title, folder, then the T3 project before « · ».
    let names = ["Budgy", "CutMax", "Deep Work", "Servidor HP"]
    func project(_ title: String, _ root: String) -> String? { T3ProjectRules.resolve(title, root: root, projects: read.projects, names: names) }
    try check("T3 project rules: the T3 project's name is a Deep Work project", project("Deep Work", "/elsewhere") == "Deep Work")
    try check("T3 project rules: a folder of its workspace, deepest first, «-» and «_» as spaces",
              project("Budky", "/Users/a/Developer/t3-workspaces/budgy/repos/budky") == "Budgy"
              && project("Marketing", "/Users/a/Developer/CutMax/Marketing/marketing-api") == "CutMax"
              && project("deep", "/Users/a/Developer/deep-work") == "Deep Work")
    try check("T3 project rules: «X · Y» falls back to the T3 project X", project("Budky · Vídeos", "/Users/a/Developer/creator-kit") == "Budgy")
    try check("T3 project rules: no match → «Sin proyecto»", project("Personal T3", "/Users/a/notes") == nil)

    let link = root.appendingPathComponent("environment-id")
    try "6f625261-8d2b\n".write(to: link, atomically: true, encoding: .utf8)
    try check("«Abrir en T3» builds T3's own thread link", T3AgentReader.link(thread: "mcp:launch:ab/c", environment: link)?.absoluteString == "t3code://threads/6f625261-8d2b/mcp:launch:ab%2Fc"
              && T3AgentReader.link(thread: "x", environment: root.appendingPathComponent("none")) == nil)
    let missing = T3AgentReader(T3WorkReader(database: root.appendingPathComponent("none.sqlite"))).read(from: .distantPast, to: .distantFuture)
    try check("Without T3 the agents reader says so", missing == .failure(.missing))
}
