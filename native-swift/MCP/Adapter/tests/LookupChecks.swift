import Foundation
import DeepWorkMCP

/// The assistant's private server: only the read-only lookups, validated before they reach the composition.
func lookupChecks(_ checks: Checks, token: String) async throws {
    let asked = Box<[MCPLookup]>([])
    let server = MCPServer(configuration: MCPServerConfiguration(port: 0, timeZone: madrid), token: token) { lookup in
        asked.update { $0.append(lookup) }
        if case .thread(id: "missing", _) = lookup { return .unavailable("T3 Code: no existe ese hilo") }
        return .json(Data(#"{"threads":[{"id":"t1","title":"Daily CutMax"}]}"#.utf8))
    }
    let port = try await server.start()
    defer { server.stop() }

    let tools = (try await rpc(port, token: token, "tools/list")).result["tools"] as? [[String: Any]] ?? []
    try checks.expect("the assistant server lists only the four read-only lookups",
                      tools.compactMap { $0["name"] as? String } == ["t3_threads", "t3_search", "t3_thread", "notion_meetings"])
    try checks.expect("every lookup is annotated read-only with a closed schema", tools.allSatisfy {
        ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true
            && ($0["inputSchema"] as? [String: Any])?["additionalProperties"] as? Bool == false
    })
    let planner = try await call(port, token: token, "get_day", [:])
    let unknown = try await rpc(port, token: token, "tools/call", ["name": "propose_tasks", "arguments": [:]])
    try checks.expect("planner tools are unknown on the assistant server",
                      (unknown.json["error"] as? [String: Any])?["code"] as? Int == -32602 && planner.isEmpty)

    let listed = try await call(port, token: token, "t3_threads", [:])
    try checks.expect("a lookup answers its JSON as structured content and text",
                      !isToolError(listed) && (listed["structuredContent"] as? [String: Any])?["threads"] != nil && toolText(listed).contains("Daily CutMax"))
    _ = try await call(port, token: token, "t3_threads", ["days": 7, "project": " CutMax "])
    _ = try await call(port, token: token, "t3_search", ["text": "daily", "days": 30])
    _ = try await call(port, token: token, "t3_thread", ["id": "mcp:launch:abc%3A1"])
    _ = try await call(port, token: token, "notion_meetings", ["from": "2026-11-10", "to": "2026-11-16"])
    _ = try await call(port, token: token, "notion_meetings", ["to": "2026-11-16"])
    let missing = try await call(port, token: token, "t3_thread", ["id": "missing"])
    try checks.expect("a source that cannot answer is a tool error with its reason",
                      isToolError(missing) && toolText(missing) == "T3 Code: no existe ese hilo")
    try checks.expect("arguments reach the composition validated, defaults filled", asked.value == [
        .threads(days: 2, project: nil), .threads(days: 7, project: "CutMax"), .search(text: "daily", days: 30),
        .thread(id: "mcp:launch:abc%3A1", messages: 12),
        .meetings(from: MCPDate("2026-11-10")!, to: MCPDate("2026-11-16")!),
        .meetings(from: MCPDate("2026-11-09")!, to: MCPDate("2026-11-16")!), .thread(id: "missing", messages: 12),
    ])

    let before = asked.value.count
    for (tool, arguments) in [("t3_thread", ["id": "x' OR 1=1 --"]), ("t3_search", ["text": "a"]), ("t3_search", ["text": "dai\nly"]),
                              ("t3_threads", ["days": 61]), ("t3_threads", ["limit": 3]), ("t3_search", ["text": "daily", "days": true]),
                              ("notion_meetings", ["from": "2026-11-16", "to": "2026-11-10"]),
                              ("notion_meetings", ["from": "2026-01-01", "to": "2026-11-10"]), ("notion_meetings", ["to": "2026-02-30"])] as [(String, [String: Any])] {
        let refused = try await call(port, token: token, tool, arguments)
        try checks.expect("invalid \(tool) arguments are a tool error: \(arguments.keys.sorted())", isToolError(refused))
    }
    try checks.expect("invalid arguments never reach the composition", asked.value.count == before)
    let anonymous = try await post(port, token: nil, json: rpcBody("tools/list"))
    try checks.expect("the assistant server also requires its bearer token", anonymous.status == 401)
    try checks.expect("an ephemeral token is well formed and fresh", try MCPTokenStore.ephemeral() != MCPTokenStore.ephemeral())
}
