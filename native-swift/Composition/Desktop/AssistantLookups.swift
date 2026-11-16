import Foundation
import TasksAdapter
import DeepWorkMCP

/// Answers the assistant's read-only lookups: Ángel's T3 Code threads from T3's database (`sqlite3 -readonly`, like
/// `T3WorkReader`) and his meeting notes from Notion (the `assistant.meetings` base of organizer.json). Every answer is
/// bounded so a few calls fit the model's context; nothing here writes to T3, Notion or a file.
struct AssistantLookups: Sendable {
    let t3: T3WorkReader
    /// The meetings base, or why it cannot be read; resolved on each call (organizer.json and the keychain).
    let meetings: @Sendable () -> Result<NotionMeetingReader, LookupProblem>
    let timeZone: TimeZone
    let now: @Sendable () -> Date

    static let threadLimit = 40, searchRows = 40, searchThreads = 12, snippetsPerThread = 3, snippetRadius = 220
    static let messageCharacters = 2_500, meetingLimit = 8

    struct LookupProblem: Error { let message: String }

    func answer(_ lookup: MCPLookup) async -> MCPLookupAnswer {
        switch lookup {
        case let .threads(days, project): return t3(Self.threadsQuery(since: since(days))) { encode(["threads": threads($0, project: project)]) }
        case let .search(text, days): return t3(Self.searchQuery(text, since: since(days))) { encode(search($0, text: text)) }
        case let .thread(id, count): return t3(Self.threadQuery(id, messages: count)) { thread($0) }
        case let .meetings(from, to): return await meetingNotes(from: from.description, to: to.description)
        }
    }

    // MARK: T3 Code

    private func since(_ days: Int) -> Date { now().addingTimeInterval(-Double(days) * 86_400) }

    private func t3(_ sql: String, _ shape: ([[String: Any]]) -> MCPLookupAnswer) -> MCPLookupAnswer {
        switch t3.rows(sql) {
        case let .success(rows): return shape(rows)
        case .failure(.missing): return .unavailable("T3 Code no está instalado en este Mac.")
        case .failure(.timedOut): return .unavailable("T3 Code: la lectura tardó demasiado; prueba con menos días.")
        case .failure(.unreadable): return .unavailable("T3 Code: no se pudo leer su base de datos.")
        }
    }

    /// Text for a SQL string literal: quotes doubled, no control characters (the tool already refused them).
    static func literal(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init))
            .replacingOccurrences(of: "'", with: "''")
    }

    private static let live = """
        t.deleted_at IS NULL AND COALESCE(json_extract(t.payload_json, '$.lineage.relationshipToParent'), '') <> 'subagent'
        """

    static func threadsQuery(since: Date) -> String {
        """
        SELECT t.thread_id AS id, t.title AS title, COALESCE(p.title, '') AS project, max(m.created_at) AS last,
               sum(m.role = 'user' AND COALESCE(json_extract(m.payload_json, '$.createdBy'), 'user') = 'user') AS mine,
               json_extract(t.payload_json, '$.settledAt') AS settled
        FROM orchestration_v2_projection_threads t
        JOIN orchestration_v2_projection_messages m ON m.thread_id = t.thread_id
        LEFT JOIN projection_projects p ON p.project_id = t.project_id
        WHERE \(live) AND m.created_at >= '\(T3WorkReader.stamp(since))'
        GROUP BY t.thread_id ORDER BY last DESC LIMIT 200;
        """
    }

    static func searchQuery(_ text: String, since: Date) -> String {
        """
        SELECT m.thread_id AS id, t.title AS title, COALESCE(p.title, '') AS project, m.role AS role, m.created_at AS at,
               substr(json_extract(m.payload_json, '$.text'), 1, 6000) AS text,
               COALESCE(json_extract(m.payload_json, '$.createdBy'), 'user') AS by
        FROM orchestration_v2_projection_messages m
        JOIN orchestration_v2_projection_threads t ON t.thread_id = m.thread_id
        LEFT JOIN projection_projects p ON p.project_id = t.project_id
        WHERE \(live) AND m.created_at >= '\(T3WorkReader.stamp(since))'
          AND instr(lower(json_extract(m.payload_json, '$.text')), lower('\(literal(text))')) > 0
        ORDER BY m.created_at DESC LIMIT \(searchRows);
        """
    }

    static func threadQuery(_ id: String, messages: Int) -> String {
        let thread = literal(id)
        return """
        SELECT 'thread' AS kind, t.title AS title, COALESCE(p.title, '') AS project, json_extract(t.payload_json, '$.settledAt') AS settled,
               NULL AS role, NULL AS at, NULL AS text, NULL AS by
        FROM orchestration_v2_projection_threads t LEFT JOIN projection_projects p ON p.project_id = t.project_id
        WHERE t.thread_id = '\(thread)' AND t.deleted_at IS NULL
        UNION ALL
        SELECT * FROM (
          SELECT 'message', NULL, NULL, NULL, m.role, m.created_at, substr(json_extract(m.payload_json, '$.text'), 1, \(messageCharacters + 1)),
                 COALESCE(json_extract(m.payload_json, '$.createdBy'), 'user')
          FROM orchestration_v2_projection_messages m
          WHERE m.thread_id = '\(thread)' AND length(trim(COALESCE(json_extract(m.payload_json, '$.text'), ''))) > 0
          ORDER BY m.created_at DESC LIMIT \(messages)
        );
        """
    }

    private func local(_ stamp: Any?) -> String? {
        guard let text = stamp as? String, let date = OriginTime.instant(text) else { return nil }
        let format = ISO8601DateFormatter()
        format.timeZone = timeZone
        format.formatOptions = [.withInternetDateTime]
        return format.string(from: date)
    }

    private func threads(_ rows: [[String: Any]], project: String?) -> [[String: Any]] {
        let wanted = project.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        return rows.filter { row in
            guard let wanted else { return true }
            return (row["project"] as? String ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(wanted)
        }.prefix(Self.threadLimit).map { row in
            ["id": row["id"] as? String ?? "", "title": row["title"] as? String ?? "", "project": row["project"] as? String ?? "",
             "lastActivity": local(row["last"]) ?? "", "messagesByAngel": row["mine"] as? Int ?? 0, "completed": row["settled"] is String] as [String: Any]
        }
    }

    private func search(_ rows: [[String: Any]], text: String) -> [String: Any] {
        var order: [String] = [], found: [String: [String: Any]] = [:]
        for row in rows {
            guard let id = row["id"] as? String else { continue }
            if found[id] == nil {
                guard order.count < Self.searchThreads else { continue }
                order.append(id)
                found[id] = ["id": id, "title": row["title"] as? String ?? "", "project": row["project"] as? String ?? "", "matches": [[String: Any]]()]
            }
            var matches = found[id]!["matches"] as! [[String: Any]]
            guard matches.count < Self.snippetsPerThread else { continue }
            matches.append(["at": local(row["at"]) ?? "", "author": Self.author(row),
                            "snippet": Self.snippet(row["text"] as? String ?? "", around: text)])
            found[id]!["matches"] = matches
        }
        return ["query": text, "threads": order.compactMap { found[$0] }]
    }

    /// Who wrote a message: Ángel, the thread's agent, or another agent writing as the user.
    static func author(_ row: [String: Any]) -> String {
        row["role"] as? String == "user" ? (row["by"] as? String == "user" ? "Ángel" : "otro agente") : "agente"
    }

    /// About `snippetRadius` characters on each side of the first match, on one line.
    static func snippet(_ text: String, around query: String) -> String {
        let flat = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard let range = flat.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else { return String(flat.prefix(2 * snippetRadius)) }
        let start = flat.index(range.lowerBound, offsetBy: -snippetRadius, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(range.upperBound, offsetBy: snippetRadius, limitedBy: flat.endIndex) ?? flat.endIndex
        return (start > flat.startIndex ? "…" : "") + flat[start..<end] + (end < flat.endIndex ? "…" : "")
    }

    private func thread(_ rows: [[String: Any]]) -> MCPLookupAnswer {
        guard let head = rows.first(where: { $0["kind"] as? String == "thread" }) else {
            return .unavailable("T3 Code: no existe ese hilo (usa un id de t3_threads o t3_search).")
        }
        let messages = rows.filter { $0["kind"] as? String == "message" }.reversed().map { row -> [String: Any] in
            let text = row["text"] as? String ?? ""
            return ["at": local(row["at"]) ?? "", "author": Self.author(row),
                    "text": text.count > Self.messageCharacters ? String(text.prefix(Self.messageCharacters)) + "…" : text]
        }
        return encode(["title": head["title"] as? String ?? "", "project": head["project"] as? String ?? "",
                       "completed": head["settled"] is String, "messages": Array(messages)])
    }

    // MARK: Notion

    private func meetingNotes(from: String, to: String) async -> MCPLookupAnswer {
        switch meetings() {
        case let .failure(problem): return .unavailable(problem.message)
        case let .success(reader):
            do {
                let notes = try await reader.meetings(from: from, to: to, limit: Self.meetingLimit)
                return encode(["from": from, "to": to, "meetings": notes.map { ["title": $0.title, "day": $0.day, "text": $0.text] }])
            } catch {
                return .unavailable("Reuniones de Notion: " + AssistantReferenceLoader.describe(error) + ".")
            }
        }
    }

    private func encode(_ object: [String: Any]) -> MCPLookupAnswer {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return .unavailable("Respuesta no válida.") }
        return .json(data)
    }
}

extension AssistantLookups {
    /// Production: T3's database in `home` and the meetings base named in organizer.json, its token from the keychain.
    static func production(home: URL, credentials: @escaping @Sendable (String) throws -> String?) -> AssistantLookups {
        let file = home.appendingPathComponent(OrganizerConfiguration.path)
        return AssistantLookups(
            t3: T3WorkReader(database: home.appendingPathComponent(".t3/userdata/statev2.sqlite"), timeout: 15),
            meetings: {
                guard case let .loaded(settings) = OrganizerConfiguration.load(file), let meetings = settings.assistant.meetings else {
                    return .failure(LookupProblem(message: "Reuniones de Notion: no están configuradas en Deep Work."))
                }
                switch Result(catching: { try credentials(meetings.workspace) }) {
                case let .success(token?) where !token.isEmpty:
                    return .success(NotionMeetingReader(token: token, databaseID: meetings.databaseID, dateProperty: meetings.dateProperty ?? "Fecha",
                                                        characterLimit: 6_000))
                case .success: return .failure(LookupProblem(message: "Reuniones de Notion: falta el token de \(meetings.workspace) (pégalo en Ajustes)."))
                case .failure: return .failure(LookupProblem(message: "Reuniones de Notion: no se pudo leer el llavero."))
                }
            },
            timeZone: .current, now: Date.init)
    }
}
