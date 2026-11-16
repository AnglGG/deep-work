import Foundation
@testable import DesktopComposition

/// A small database with T3's real table and column names: only Ángel's own messages, in range, reach the AI.
func t3WorkReaderChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let database = root.appendingPathComponent("statev2.sqlite")
    try? FileManager.default.removeItem(at: database)
    func message(_ id: String, _ thread: String, _ role: String, _ at: String, _ text: String, by: String? = "user") -> String {
        let payload = (try? String(data: JSONSerialization.data(withJSONObject: by.map { ["text": text, "createdBy": $0] } ?? ["text": text]), encoding: .utf8)!)!
        return "INSERT INTO orchestration_v2_projection_messages VALUES ('\(id)', '\(thread)', '\(role)', '\(at)', '\(payload.replacingOccurrences(of: "'", with: "''"))');"
    }
    let script = [
        "CREATE TABLE projection_projects (project_id TEXT PRIMARY KEY, title TEXT NOT NULL);",
        "CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT PRIMARY KEY, project_id TEXT NOT NULL, title TEXT NOT NULL, deleted_at TEXT, payload_json TEXT NOT NULL);",
        "CREATE TABLE orchestration_v2_projection_messages (message_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, role TEXT NOT NULL, created_at TEXT NOT NULL, payload_json TEXT NOT NULL);",
        "CREATE TABLE orchestration_v2_projection_runs (run_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, completed_at TEXT);",
        "INSERT INTO orchestration_v2_projection_runs VALUES ('r1', 't1', '2026-11-10T09:25:00.000Z');",
        "INSERT INTO projection_projects VALUES ('mcp:dw', 'Deep Work');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('t1', 'mcp:dw', 'Franja de actividad', NULL, '{}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('t2', 'nada', 'Sin proyecto', NULL, '{}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('sub', 'mcp:dw', 'Sol review', NULL, '{\"lineage\":{\"relationshipToParent\":\"subagent\"}}');",
        "INSERT INTO orchestration_v2_projection_threads VALUES ('gone', 'mcp:dw', 'Borrado', '2026-11-10T00:00:00Z', '{}');",
        message("m1", "t1", "user", "2026-11-10T09:00:00.000Z", "Mira la franja\nde hoy"),
        message("m2", "t1", "assistant", "2026-11-10T09:01:00.000Z", "Respuesta del agente"),
        message("m3", "t1", "user", "2026-11-10T09:02:00.000Z", "Encargo de otro agente", by: "agent"),
        message("m4", "t1", "user", "2026-11-10T09:30:00.000Z", "/compact"),
        message("m5", "t1", "user", "2026-11-10T10:00:00.000Z", "[Assistant quote](t3-citation://v1/x/y) ¿y esto? It's ok"),
        message("m6", "t2", "user", "2026-11-10T11:00:00.000Z", "Otra cosa", by: nil),
        message("m7", "sub", "user", "2026-11-10T11:30:00.000Z", "Revisión", by: nil),
        message("m8", "gone", "user", "2026-11-10T11:40:00.000Z", "Borrado"),
        message("m9", "t2", "user", "2026-11-09T11:00:00.000Z", "Fuera de rango"),
        message("a1", "t1", "assistant", "2026-11-10T10:05:00.000Z", "**Hecho:** ![Vídeo v3](/Users/x/v3.mp4)\ninstalado", by: nil),
        message("a2", "t1", "assistant", "2026-11-10T10:06:00.000Z", "  ", by: nil),
        message("a3", "t1", "assistant", "2026-11-11T01:00:00.000Z", "Después del rango", by: nil),
        message("a4", "sub", "assistant", "2026-11-10T11:31:00.000Z", "Del subagente", by: nil),
    ].joined(separator: "\n")
    let create = Process()
    create.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    create.arguments = [database.path, script]
    try create.run(); create.waitUntilExit()
    try check("T3 fixture database builds", create.terminationStatus == 0)

    let iso = ISO8601DateFormatter()
    let reader = T3WorkReader(database: database)
    let result = reader.threads(from: iso.date(from: "2026-11-10T00:00:00Z")!, to: iso.date(from: "2026-11-11T00:00:00Z")!)
    guard case let .success(threads) = result else { try check("T3 reader reads the database", false); return }
    try check("T3 reader keeps only Ángel's own messages of live, non-subagent threads in range",
              threads.map(\.title) == ["Franja de actividad", "Sin proyecto"]
              && threads[0].project == "Deep Work" && threads[1].project == "")
    try check("T3 messages become one line; commands drop and quote links read «(cita)»",
              threads[0].messages == ["Mira la franja de hoy", "(cita) ¿y esto? It's ok"])
    try check("T3 thread spans from Ángel's first to his last message (commands count as activity)",
              threads[0].first == iso.date(from: "2026-11-10T09:00:00Z") && threads[0].last == iso.date(from: "2026-11-10T10:00:00Z"))
    try check("T3 thread carries the agent's last non-empty answer before the end, as one line without Markdown paths",
              threads[0].result == "Hecho: Vídeo v3 instalado" && threads[1].result == nil)
    let empty = reader.threads(from: iso.date(from: "2026-11-12T00:00:00Z")!, to: iso.date(from: "2026-11-13T00:00:00Z")!)
    try check("A day without T3 messages is empty, not an error", empty == .success([]))
    let missing = T3WorkReader(database: root.appendingPathComponent("none.sqlite")).threads(from: .distantPast, to: .distantFuture)
    try check("Without T3 installed the reader says so", missing == .failure(.missing))
    // m4 (09:30) answers the run that ended 09:25; m5 follows m4 with no new run; t2 never had a run; m3 was an agent's.
    let gaps = reader.replyGaps(from: iso.date(from: "2026-11-10T00:00:00Z")!, to: iso.date(from: "2026-11-11T00:00:00Z")!)
    guard case let .success(replies) = gaps else { try check("T3 reply gaps read the database", false); return }
    try check("T3 reply gaps count only Ángel's first message after a finished run, in seconds",
              replies.count == 1 && replies[0].seconds == 300 && replies[0].at == iso.date(from: "2026-11-10T09:30:00Z"))
    try check("A message date of any precision parses", OriginTime.instant("2026-11-10T15:22:41.612000Z") == iso.date(from: "2026-11-10T15:22:41Z")
              && OriginTime.instant("2026-11-10T15:22:41+01:00") == iso.date(from: "2026-11-10T14:22:41Z"))
    // The hand-written fast path reads every date exactly as the formatter does, and leaves the rest to it.
    var rng = SystemRandomNumberGenerator(), agrees = true
    for _ in 0..<3_000 {
        let date = Date(timeIntervalSince1970: TimeInterval(Int.random(in: -2_000_000_000...4_000_000_000, using: &rng)))
        let zone = TimeZone(secondsFromGMT: [0, 3_600, -18_000, 19_800, -34_200, 50_400].randomElement(using: &rng)!)!
        let writer = ISO8601DateFormatter(); writer.timeZone = zone
        var text = writer.string(from: date)
        if Bool.random(using: &rng), let t = text.firstIndex(of: "Z") ?? text.lastIndex(where: { $0 == "+" || $0 == "-" }) {
            text.insert(contentsOf: "." + String(Int.random(in: 0...999_999, using: &rng)), at: t)
        }
        if OriginTime.fast(text) != date { agrees = false; break }
    }
    try check("The fast date path equals the formatter on 3000 dates with fractions and offsets", agrees)
    try check("The fast date path handles century leap years and truncated input",
              ["1900-02-28T12:00:00Z", "2000-02-29T12:00:00Z", "2100-02-28T12:00:00-09:30"].allSatisfy { OriginTime.fast($0) == iso.date(from: $0) }
              && ["1900-02-29T12:00:00Z", "2100-02-29T12:00:00Z", "2026-11-10T15:22:41.", "2026-11-10T15:22:41.5", "2026-11-10T15:22:41+01",
                  "2026-11-10T15:22:41+01:0", "2026-11-10T15:22:41Zx"].allSatisfy { OriginTime.fast($0) == nil })
    try check("Malformed or unusual dates leave the fast path and still parse or fail like the formatter",
              ["2026-02-30T10:00:00Z", "2026-11-10 15:22:41Z", "2026-11-10T15:22:41", "2026-11-10T25:00:00Z", "x"].allSatisfy { OriginTime.fast($0) == nil }
              && OriginTime.instant("2026-02-30T10:00:00Z") == iso.date(from: "2026-02-30T10:00:00Z"))
}
