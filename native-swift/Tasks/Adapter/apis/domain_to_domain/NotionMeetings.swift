import Foundation

/// One meeting page of a Notion «Reuniones» database: its title, its day (yyyy-MM-dd) and its content as plain text.
public struct NotionMeetingNote: Equatable, Sendable {
    public var title: String, day: String, text: String
    public init(title: String, day: String, text: String) { self.title = title; self.day = day; self.text = text }
}

/// Reads meeting summaries for the assistant: read-only (a query and the pages' blocks), never writes to Notion.
public final class NotionMeetingReader: @unchecked Sendable {
    let token: String, databaseID: String, dateProperty: String
    let transport: TaskTransport
    /// Reading a page's blocks stops once its text reaches this, so a long transcript costs few requests.
    let characterLimit: Int
    let base = URL(string: "https://api.notion.com/v1/")!

    public init(token: String, databaseID: String, dateProperty: String = "Fecha",
                transport: TaskTransport = URLSessionTaskTransport(), characterLimit: Int = 8_000) {
        self.token = token; self.databaseID = databaseID; self.dateProperty = dateProperty
        self.transport = transport; self.characterLimit = characterLimit
    }

    /// Meetings dated from `from` to `to` (yyyy-MM-dd, both included), newest first, at most `limit`.
    public func meetings(from: String, to: String, limit: Int = 10) async throws -> [NotionMeetingNote] {
        let filter: [String: Any] = ["and": [["property": dateProperty, "date": ["on_or_after": from]],
                                             ["property": dateProperty, "date": ["on_or_before": to]]]]
        let body: [String: Any] = ["page_size": limit, "filter": filter,
                                   "sorts": [["property": dateProperty, "direction": "descending"]]]
        let (data, response) = try await send("databases/\(databaseID)/query", "POST", body)
        let object = try HTTP.json(HTTP.checked(data, response))
        var heads: [(id: String, title: String, day: String)] = []
        for page in (object["results"] as? [[String: Any]] ?? []).prefix(limit) {
            guard let id = page["id"] as? String else { continue }
            let properties = page["properties"] as? [String: [String: Any]] ?? [:]
            let title = properties.values.first { $0["type"] as? String == "title" }
                .flatMap { Self.plain($0["title"]) } ?? ""
            let day = ((properties[dateProperty]?["date"] as? [String: Any])?["start"] as? String).map { String($0.prefix(10)) } ?? ""
            heads.append((id, title, day))
        }
        // The pages' blocks are read side by side: ten meetings cost the time of the longest, not of all of them.
        let texts = try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for (index, head) in heads.enumerated() {
                group.addTask {
                    var lines: [String] = []
                    try await self.read(head.id, depth: 0, into: &lines)
                    return (index, lines.joined(separator: "\n"))
                }
            }
            var texts = [String](repeating: "", count: heads.count)
            for try await (index, text) in group { texts[index] = text }
            return texts
        }
        return heads.enumerated().map { NotionMeetingNote(title: $1.title, day: $1.day, text: texts[$0]) }
    }

    /// The block tree as Markdown-like lines, three levels deep.
    func read(_ block: String, depth: Int, into lines: inout [String]) async throws {
        var cursor: String?
        repeat {
            var path = "blocks/\(block)/children?page_size=100"
            if let cursor { path += "&start_cursor=\(cursor)" }
            let (data, response) = try await send(path, "GET", nil)
            let object = try HTTP.json(HTTP.checked(data, response))
            for child in object["results"] as? [[String: Any]] ?? [] {
                if lines.reduce(0, { $0 + $1.count + 1 }) >= characterLimit { return }
                if let line = Self.line(child, depth: depth) { lines.append(line) }
                if depth < 2, child["has_children"] as? Bool == true, let id = child["id"] as? String {
                    try await read(id, depth: depth + 1, into: &lines)
                }
            }
            cursor = object["has_more"] as? Bool == true ? object["next_cursor"] as? String : nil
        } while cursor != nil
    }

    static func line(_ block: [String: Any], depth: Int) -> String? {
        guard let type = block["type"] as? String, let content = block[type] as? [String: Any],
              let text = plain(content["rich_text"]), !text.isEmpty else { return nil }
        let indent = String(repeating: "  ", count: depth)
        switch type {
        case "heading_1": return "# " + text
        case "heading_2": return "## " + text
        case "heading_3": return "### " + text
        case "bulleted_list_item", "toggle": return indent + "- " + text
        case "numbered_list_item": return indent + "1. " + text
        case "to_do": return indent + (content["checked"] as? Bool == true ? "- [x] " : "- [ ] ") + text
        default: return indent + text
        }
    }

    static func plain(_ value: Any?) -> String? {
        (value as? [[String: Any]])?.compactMap { $0["plain_text"] as? String }.joined()
    }

    func send(_ path: String, _ method: String, _ body: [String: Any]?) async throws -> (Data, HTTPURLResponse) {
        let url = URL(string: path, relativeTo: base)!.absoluteURL
        return try await transport.send(HTTP.request(url, method: method, token: token,
            headers: ["Notion-Version": NotionSource.version, "Content-Type": "application/json"], body: body.map(HTTP.body)))
    }
}
