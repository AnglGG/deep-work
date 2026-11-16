import Foundation

/// One T3 conversation with agent turns in the read range (subagents and deleted threads left out): its turns, Ángel's
/// own messages and what T3 keeps about his visits. Read-only from T3's database, never written.
struct T3AgentThread: Equatable, Sendable {
    struct Turn: Equatable, Sendable {
        var start: Date
        /// nil while the turn runs.
        var end: Date?
        /// T3's status: «running», «completed», «failed», «cancelled», «interrupted».
        var status: String
    }
    var id: String
    var title: String
    /// T3's project title and folder («Budky · Vídeos», «/Users/…/creator-kit»).
    var project: String
    var root: String
    var archived = false
    var visited: Date?
    var settled: Date?
    var snoozed: Date?
    /// Oldest first.
    var turns: [Turn] = []
    /// When Ángel wrote in it (his own messages, never an agent's), oldest first.
    var mine: [Date] = []
    /// Ángel wrote in it at least once, ever. A thread an agent launched (a handoff, `delegate_task`, a scheduled task)
    /// whose messages are all the agent's is not his: it never shows as «En marcha», in the notch or on the lane.
    var owned = true
}

/// What T3 says about agents in a range, plus every live T3 project (title → folder) for the project rules.
struct T3Agents: Equatable, Sendable {
    var threads: [T3AgentThread] = []
    var projects: [String: String] = [:]
}

/// Reads agent turns from `~/.t3/userdata/statev2.sqlite` with `sqlite3 -readonly`, like `T3WorkReader`. No AI and no
/// writes: every figure comes from T3's own turn and message dates.
struct T3AgentReader: Sendable {
    let base: T3WorkReader
    init(_ base: T3WorkReader = T3WorkReader()) { self.base = base }

    /// Turns that overlap [start, end) (or still run), their live threads, and Ángel's messages in those threads from
    /// `start` on, with no upper bound: a wait that began in range ends at his next message, whenever it came.
    func read(from start: Date, to end: Date) -> Result<T3Agents, T3WorkReader.Failure> {
        base.rows(Self.query(from: start, to: end)).map(Self.parse)
    }

    /// What changes whenever T3 writes: modification time and size of the database and of its WAL (two `stat`, no
    /// sqlite3). nil without a readable database.
    func stamp() -> String? {
        let files = FileManager.default, path = base.database.path
        guard files.isReadableFile(atPath: path) else { return nil }
        func part(_ path: String) -> String {
            let attributes = try? files.attributesOfItem(atPath: path)
            let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
            return "\(modified)/\((attributes?[.size] as? NSNumber)?.int64Value ?? -1)"
        }
        return part(path) + "|" + part(path + "-wal")
    }

    /// How far before the range turns and messages are read, so waits crossing its start are rebuilt.
    static let lookback: TimeInterval = 72 * 3600

    static func query(from start: Date, to end: Date) -> String {
        // Turns and messages from a little earlier: a wait that began before the range still counts inside it.
        let from = T3WorkReader.literal(start), until = T3WorkReader.literal(end)
        let back = T3WorkReader.literal(start.addingTimeInterval(-lookback))
        return """
        WITH turns AS (
          SELECT thread_id AS thread, status, started_at AS s, completed_at AS e
          FROM orchestration_v2_projection_provider_turns
          WHERE started_at IS NOT NULL AND started_at < '\(until)' AND (completed_at IS NULL OR completed_at >= '\(back)')
        ),
        mine AS (
          SELECT thread_id, created_at FROM orchestration_v2_projection_messages
          WHERE role = 'user' AND COALESCE(json_extract(payload_json, '$.createdBy'), 'user') = 'user' AND created_at >= '\(back)'
        ),
        live AS (
          SELECT t.thread_id, t.title, t.archived_at, t.payload_json, COALESCE(p.title, '') AS project, COALESCE(p.workspace_root, '') AS root,
                 EXISTS (SELECT 1 FROM orchestration_v2_projection_messages m WHERE m.thread_id = t.thread_id AND m.role = 'user'
                         AND COALESCE(json_extract(m.payload_json, '$.createdBy'), 'user') = 'user') AS owned
          FROM orchestration_v2_projection_threads t
          LEFT JOIN projection_projects p ON p.project_id = t.project_id
          WHERE t.deleted_at IS NULL
            AND COALESCE(json_extract(t.payload_json, '$.lineage.relationshipToParent'), '') <> 'subagent'
            AND (t.thread_id IN (SELECT thread FROM turns)
                 OR t.thread_id IN (SELECT thread_id FROM mine WHERE created_at >= '\(from)' AND created_at < '\(until)'))
        )
        SELECT 'project' AS kind, NULL AS thread, title, workspace_root AS root, NULL AS project, NULL AS archived,
               NULL AS visited, NULL AS settled, NULL AS snoozed, NULL AS status, NULL AS s, NULL AS e, NULL AS owned
        FROM projection_projects WHERE deleted_at IS NULL
        UNION ALL
        SELECT 'thread', thread_id, title, root, project, archived_at,
               unixepoch(json_extract(payload_json, '$.lastVisitedAt'), 'subsec'), unixepoch(json_extract(payload_json, '$.settledAt'), 'subsec'),
               unixepoch(json_extract(payload_json, '$.snoozedUntil'), 'subsec'), NULL, NULL, NULL, owned
        FROM live
        UNION ALL
        SELECT 'turn', thread, NULL, NULL, NULL, NULL, NULL, NULL, NULL, status, unixepoch(s, 'subsec'), unixepoch(e, 'subsec'), NULL
        FROM turns WHERE thread IN (SELECT thread_id FROM live)
        UNION ALL
        SELECT 'user', thread_id, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, unixepoch(created_at, 'subsec'), NULL, NULL
        FROM mine WHERE thread_id IN (SELECT thread_id FROM live);
        """
    }

    static func parse(_ rows: [[String: Any]]) -> T3Agents {
        var result = T3Agents(), order: [String] = [], threads: [String: T3AgentThread] = [:]
        // sqlite3 gives the dates as seconds (`unixepoch`): no text to parse, the largest cost of each read.
        func date(_ key: String, _ row: [String: Any]) -> Date? { (row[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } }
        for row in rows where row["kind"] as? String == "project" {
            if let title = row["title"] as? String { result.projects[title] = row["root"] as? String ?? "" }
        }
        for row in rows where row["kind"] as? String == "thread" {
            guard let id = row["thread"] as? String else { continue }
            order.append(id)
            threads[id] = T3AgentThread(id: id, title: row["title"] as? String ?? "", project: row["project"] as? String ?? "",
                root: row["root"] as? String ?? "", archived: row["archived"] is String, visited: date("visited", row),
                settled: date("settled", row), snoozed: date("snoozed", row), owned: (row["owned"] as? NSNumber)?.boolValue ?? true)
        }
        for row in rows {
            guard let id = row["thread"] as? String, threads[id] != nil else { continue }
            switch row["kind"] as? String {
            case "turn":
                guard let start = date("s", row) else { continue }
                threads[id]!.turns.append(.init(start: start, end: date("e", row), status: row["status"] as? String ?? ""))
            case "user":
                if let at = date("s", row) { threads[id]!.mine.append(at) }
            default: continue
            }
        }
        result.threads = order.compactMap { id in
            threads[id].map { var thread = $0; thread.turns.sort { $0.start < $1.start }; thread.mine.sort(); return thread }
        }
        return result
    }
}

extension T3AgentReader {
    /// T3's deep link to a thread: `t3code://threads/<environment>/<thread>`, the environment id T3 keeps in
    /// `~/.t3/userdata/environment-id`. Read when Ángel clicks, a few bytes.
    static func link(thread: String, environment file: URL) -> URL? {
        guard let raw = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let environment = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard !environment.isEmpty, let env = environment.addingPercentEncoding(withAllowedCharacters: allowed),
              let id = thread.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "t3code://threads/\(env)/\(id)")
    }
}
