import Foundation
import AssistantDomain

/// What Ángel wrote in T3 Code, read-only from T3's local database (`~/.t3/userdata/statev2.sqlite`): for each
/// conversation he wrote in, its title, its project, when he wrote, his own messages and the start of the agent's last
/// answer up to the end of the range (what came out of it). Other agent messages, subagent threads, slash commands and
/// deleted threads are left out. It never writes to T3 and never copies the database
/// (it is several GB); `sqlite3 -readonly` reads it while T3 keeps writing.
struct T3WorkReader: Sendable {
    let database: URL
    let timeout: TimeInterval
    /// At most this many of Ángel's messages per read, the latest kept.
    static let rowLimit = 600, textLimit = 400, resultLimit = 500

    init(database: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/userdata/statev2.sqlite"),
         timeout: TimeInterval = 8) {
        self.database = database; self.timeout = timeout
    }

    enum Failure: Error, Equatable { case missing, unreadable, timedOut }

    func threads(from start: Date, to end: Date) -> Result<[AssistantThread], Failure> {
        rows(Self.query(from: start, to: end)).map(Self.group)
    }

    /// Runs one read-only query and returns its rows (none: empty). Shared with `T3AgentReader`.
    func rows(_ sql: String) -> Result<[[String: Any]], Failure> {
        guard FileManager.default.isReadableFile(atPath: database.path) else { return .failure(.missing) }
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = ["-readonly", "-json", database.path, sql]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return .failure(.unreadable) }
        // Read while it runs: a full pipe would block sqlite3 before it exits.
        var data = Data()
        let reading = DispatchQueue.global(qos: .utility)
        let read = DispatchSemaphore(value: 0)
        reading.async { data = output.fileHandleForReading.readDataToEndOfFile(); read.signal() }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate(); _ = read.wait(timeout: .now() + 1)
            return .failure(.timedOut)
        }
        read.wait()
        guard process.terminationStatus == 0 else { return .failure(.unreadable) }
        // No rows prints nothing.
        if data.allSatisfy({ $0 == 0x0A || $0 == 0x20 }) { return .success([]) }
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return .failure(.unreadable) }
        return .success(rows)
    }

    /// UTC literal for the SQL: only our own formatted dates reach it, never outside text.
    static func literal(_ date: Date) -> String {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        format.timeZone = TimeZone(identifier: "UTC")
        return format.string(from: date)
    }

    /// Ángel's messages in [start, end), oldest first, as `thread`, `title`, `project`, `at`, `text` (`kind` «user»),
    /// then for each of those threads the agent's last non-empty answer before `end` (`kind` «result»).
    static func query(from start: Date, to end: Date) -> String {
        let from = literal(start), until = literal(end)
        return """
        WITH mine AS (
          SELECT * FROM (
            SELECT m.thread_id AS thread, t.title AS title, COALESCE(p.title, '') AS project, m.created_at AS at,
                   substr(json_extract(m.payload_json, '$.text'), 1, \(textLimit)) AS text
            FROM orchestration_v2_projection_messages m
            JOIN orchestration_v2_projection_threads t ON t.thread_id = m.thread_id
            LEFT JOIN projection_projects p ON p.project_id = t.project_id
            WHERE m.role = 'user' AND COALESCE(json_extract(m.payload_json, '$.createdBy'), 'user') = 'user'
              AND t.deleted_at IS NULL
              AND COALESCE(json_extract(t.payload_json, '$.lineage.relationshipToParent'), '') <> 'subagent'
              AND m.created_at >= '\(from)' AND m.created_at < '\(until)'
            ORDER BY m.created_at DESC LIMIT \(rowLimit)
          ) ORDER BY at ASC
        )
        SELECT * FROM (
        SELECT 'user' AS kind, thread, title, project, at, text FROM mine
        UNION ALL
        SELECT 'result' AS kind, a.thread_id, '', '', a.created_at, substr(json_extract(a.payload_json, '$.text'), 1, \(resultLimit))
        FROM orchestration_v2_projection_messages a
        WHERE a.role = 'assistant' AND a.thread_id IN (SELECT DISTINCT thread FROM mine)
          AND a.created_at = (SELECT max(b.created_at) FROM orchestration_v2_projection_messages b
                              WHERE b.thread_id = a.thread_id AND b.role = 'assistant' AND b.created_at < '\(until)'
                                AND length(trim(COALESCE(json_extract(b.payload_json, '$.text'), ''))) > 0)
        ) ORDER BY at ASC;
        """
    }

    static func group(_ rows: [[String: Any]]) -> [AssistantThread] {
        var order: [String] = [], threads: [String: AssistantThread] = [:], results: [String: String] = [:]
        for row in rows {
            guard let id = row["thread"] as? String, let stamp = row["at"] as? String, let at = OriginTime.instant(stamp) else { continue }
            if row["kind"] as? String == "result" {
                let text = line(row["text"] as? String ?? "")
                if !text.isEmpty { results[id] = text }
                continue
            }
            let text = clean(row["text"] as? String ?? "")
            if var thread = threads[id] {
                thread.last = max(thread.last, at)
                if !text.isEmpty { thread.messages.append(text) }
                threads[id] = thread
            } else {
                order.append(id)
                threads[id] = AssistantThread(title: row["title"] as? String ?? "", project: row["project"] as? String ?? "",
                                              first: at, last: at, messages: text.isEmpty ? [] : [text])
            }
        }
        return order.compactMap { id in threads[id].map { var thread = $0; thread.result = results[id]; return thread } }
    }

    /// One line; a slash command («/compact») says nothing about the work and a quote link becomes «(cita)».
    static func clean(_ text: String) -> String {
        let value = line(text)
        return value.hasPrefix("/") ? "" : value
    }

    /// One line, a quote link as «(cita)» and a Markdown image or link as its words (paths say nothing of the work).
    static func line(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[[^\]]*\]\(t3-[a-z]+://[^)]*\)"#, with: "(cita)", options: .regularExpression)
            .replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
