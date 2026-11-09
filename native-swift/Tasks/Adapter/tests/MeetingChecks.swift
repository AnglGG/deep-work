import Foundation
import TasksAdapter

private func block(_ id: String, _ type: String, _ text: String, children: Bool = false) -> [String: Any] {
    ["id": id, "type": type, "has_children": children, type: ["rich_text": [["plain_text": text]]]]
}

func meetingChecks(_ checks: Checks) async throws {
    let transport = StubTransport()
    transport.handler = { request in
        let path = request.url!.path
        if path.hasSuffix("/databases/reuniones/query") {
            return Reply(json: ["results": [["id": "m1", "properties": [
                "Reunión": ["type": "title", "title": [["plain_text": "Daily 09-11-2026"]]],
                "Fecha": ["type": "date", "date": ["start": "2026-11-09"]]]]], "has_more": false])
        }
        if path.hasSuffix("/blocks/m1/children") {
            return Reply(json: ["results": [block("h", "heading_2", "Próximos pasos"),
                                            block("b1", "bulleted_list_item", "Ángel:", children: true)], "has_more": false])
        }
        if path.hasSuffix("/blocks/b1/children") {
            return Reply(json: ["results": [block("b2", "bulleted_list_item", "Diseñar las pruebas")], "has_more": false])
        }
        return Reply(status: 404)
    }
    let reader = NotionMeetingReader(token: "t", databaseID: "reuniones", transport: transport)
    let notes = try await reader.meetings(from: "2026-10-26", to: "2026-11-09")
    try checks.check("Meetings carry title, day and nested text", notes == [NotionMeetingNote(title: "Daily 09-11-2026", day: "2026-11-09",
        text: "## Próximos pasos\n- Ángel:\n  - Diseñar las pruebas")])
    let query = transport.requests[0].json
    let range = (query["filter"] as? [String: Any])?["and"] as? [[String: Any]]
    try checks.check("The query asks for the dated range, newest first",
        (range?[0]["date"] as? [String: String])?["on_or_after"] == "2026-10-26"
        && (range?[1]["date"] as? [String: String])?["on_or_before"] == "2026-11-09"
        && ((query["sorts"] as? [[String: String]])?.first?["direction"]) == "descending")
    try checks.check("Reading meetings never writes", transport.requests.allSatisfy { ["GET", "POST"].contains($0.httpMethod) }
        && transport.requests.filter { $0.httpMethod == "POST" }.allSatisfy { $0.url!.path.hasSuffix("/query") })
}
