import Foundation
import DeepWorkMCP

func tokenChecks(_ root: URL, _ checks: Checks) throws -> String {
    let directory = root.appendingPathComponent("mcp-config/nested")
    let store = MCPTokenStore(directory: directory)
    let first = try store.loadOrCreate()
    func mode(_ url: URL) throws -> Int { (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? -1 }
    try checks.expect("token is 256-bit base64url", first.count == 43 && first.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    try checks.expect("token file is mode 600 in a 700 directory", try mode(store.file) == 0o600 && mode(directory) == 0o700)
    try checks.expect("stored token is reused", try store.loadOrCreate() == first)
    let rotated = try store.rotate()
    try checks.expect("rotation replaces the stored token", rotated != first && (try store.loadOrCreate()) == rotated && (try mode(store.file)) == 0o600)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: store.file.path)
    let replaced = try store.loadOrCreate()
    try checks.expect("a token readable by others is replaced", replaced != rotated && (try mode(store.file)) == 0o600)
    try Data("short\n".utf8).write(to: store.file)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: store.file.path)
    let fresh = try store.loadOrCreate()
    try checks.expect("a malformed token is replaced", fresh != replaced && fresh.count == 43)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    try checks.expect("atomic writes leave only the token file", leftovers == ["mcp-token"])

    let command = MCPClientSetup.claudeCodeCommand(port: 52_731, token: "abc_DEF-123")
    try checks.expect("Claude Code snippet registers the HTTP server with the bearer header",
                      command == "claude mcp add --transport http --scope user deep-work http://127.0.0.1:52731/mcp --header 'Authorization: Bearer abc_DEF-123'")
    return fresh
}

func serverChecks(_ root: URL, _ checks: Checks, token: String) async throws {
    let recorder = Recorder(day: sampleDay())
    let server = recorder.makeServer(MCPServerConfiguration(port: 0, maxBodyBytes: 64 * 1024, timeZone: madrid), token: token)
    let port = try await server.start()
    defer { server.stop() }
    try checks.expect("server binds a loopback port", port > 0)

    // Handshake
    let initialize = try await post(port, token: token, json: rpcBody("initialize", ["protocolVersion": "2025-06-18", "capabilities": [:],
                                                                                    "clientInfo": ["name": "checks", "version": "1"]]))
    let info = initialize.result["serverInfo"] as? [String: Any]
    try checks.expect("initialize answers JSON with the requested version and tools capability",
                      initialize.status == 200 && initialize.headers["content-type"] == "application/json"
                      && initialize.result["protocolVersion"] as? String == "2025-06-18"
                      && (initialize.result["capabilities"] as? [String: Any])?["tools"] != nil && info?["name"] as? String == "deep-work"
                      && initialize.json["id"] as? Int == 1)
    let future = try await post(port, token: token, json: rpcBody("initialize", ["protocolVersion": "2099-01-01"], id: "init-2"))
    try checks.expect("unknown client version negotiates the latest supported", future.result["protocolVersion"] as? String == "2025-11-25"
                      && future.json["id"] as? String == "init-2")
    let initialized = try await post(port, token: token, json: rpcBody("notifications/initialized", id: nil))
    try checks.expect("notifications get 202 without body", initialized.status == 202 && initialized.body.isEmpty)
    let ping = try await rpc(port, token: token, "ping")
    try checks.expect("ping returns an empty result", ping.status == 200 && ping.result.isEmpty && ping.json["error"] == nil)

    // Listing
    let tools = (try await rpc(port, token: token, "tools/list")).result["tools"] as? [[String: Any]] ?? []
    let names = tools.compactMap { $0["name"] as? String }
    try checks.expect("tools/list exposes exactly the three tools", names == ["get_day", "propose_tasks", "propose_plan"])
    try checks.expect("each tool has a description and a closed object schema", tools.allSatisfy {
        let schema = $0["inputSchema"] as? [String: Any]
        return (($0["description"] as? String)?.count ?? 0) > 60 && schema?["type"] as? String == "object" && schema?["additionalProperties"] as? Bool == false
    })
    let annotations = tools.map { $0["annotations"] as? [String: Any] ?? [:] }
    try checks.expect("get_day is read only and nothing is destructive",
                      annotations[0]["readOnlyHint"] as? Bool == true && annotations.allSatisfy { $0["destructiveHint"] as? Bool == false })
    let actions = (((((tools[1]["inputSchema"] as? [String: Any])?["properties"] as? [String: Any])?["changes"] as? [String: Any])?["items"]
                    as? [String: Any])?["oneOf"] as? [[String: Any]] ?? []).compactMap { (($0["properties"] as? [String: Any])?["action"] as? [String: Any])?["const"] as? String }
    try checks.expect("task schema offers only create, move and postpone", actions == ["create", "move", "postpone"])

    // get_day
    let day = try await call(port, token: token, "get_day", ["date": "2030-03-04"])
    let structured = day["structuredContent"] as? [String: Any] ?? [:]
    let tasks = structured["tasks"] as? [[String: Any]] ?? []
    let blocks = structured["blocks"] as? [[String: Any]] ?? []
    let sessions = structured["sessions"] as? [[String: Any]] ?? []
    try checks.expect("get_day reads the requested date through the closure", recorder.reads.value == [MCPDate("2030-03-04")!])
    try checks.expect("get_day returns tasks, blocks, events, routines and real sessions",
                      !isToolError(day) && structured["date"] as? String == "2030-03-04" && tasks.count == 2 && blocks.count == 1
                      && (structured["events"] as? [Any])?.count == 1 && (structured["routines"] as? [Any])?.count == 1 && sessions.count == 1)
    try checks.expect("times are local ISO 8601", blocks.first?["start"] as? String == "2030-03-04T09:00:00+01:00"
                      && sessions.first?["blockId"] as? String == "block:1" && tasks.first?["due"] as? String == "2030-03-04")
    try checks.expect("text content mirrors the structured day", toolText(day).contains("\"routines\"") && toolText(day).contains("Gimnasio"))
    let today = try await call(port, token: token, "get_day", [:])
    try checks.expect("get_day without date reads today", !isToolError(today) && recorder.reads.value.last == MCPDate(Date(), timeZone: madrid))
    let readsBefore = recorder.reads.value.count
    let impossible = try await call(port, token: token, "get_day", ["date": "2030-02-30"])
    let extraField = try await call(port, token: token, "get_day", ["date": "2030-03-04", "include": "notes"])
    try checks.expect("invalid dates and unknown fields are tool errors without reading", isToolError(impossible) && isToolError(extraField)
                      && recorder.reads.value.count == readsBefore)
    recorder.failReads.update { $0 = true }
    let unreadable = try await call(port, token: token, "get_day", ["date": "2030-03-04"])
    recorder.failReads.update { $0 = false }
    try checks.expect("a failing reader is a tool error that hides internals", isToolError(unreadable) && !toolText(unreadable).contains("secret detail"))

    // propose_tasks
    let proposed = try await call(port, token: token, "propose_tasks", ["summary": "Ordenar la semana", "changes": [
        ["action": "create", "title": "  Preparar examen  ", "due": "2030-03-05", "estimateMinutes": 60, "project": "Universidad"],
        ["action": "move", "taskId": "todoist:1", "date": "2030-03-06", "time": "10:30"],
        ["action": "postpone", "taskId": "notion:budgy:7", "date": "2030-03-10"],
    ]])
    let delivered = recorder.proposals.value
    try checks.expect("valid task changes reach the proposal callback exactly", delivered.count == 1 && delivered[0].summary == "Ordenar la semana"
                      && delivered[0].content == .tasks([
                        .create(title: "Preparar examen", due: MCPDate("2030-03-05"), estimateMinutes: 60, project: "Universidad"),
                        .move(taskID: "todoist:1", date: MCPDate("2030-03-06")!, time: MCPTime("10:30")),
                        .postpone(taskID: "notion:budgy:7", date: MCPDate("2030-03-10")!)]))
    let reported = proposed["structuredContent"] as? [String: Any] ?? [:]
    try checks.expect("the agent learns the proposal id and that Ángel must confirm",
                      !isToolError(proposed) && reported["proposalId"] as? String == delivered[0].id.uuidString
                      && reported["status"] as? String == "pending_confirmation" && toolText(proposed).contains("confirmarla"))

    let rejected: [(String, [String: Any])] = [
        ("delete", ["changes": [["action": "delete", "taskId": "todoist:1"]]]),
        ("archive", ["changes": [["action": "archive", "taskId": "todoist:1"]]]),
        ("complete", ["changes": [["action": "complete", "taskId": "todoist:1"]]]),
        ("smuggled field", ["changes": [["action": "move", "taskId": "todoist:1", "date": "2030-03-06", "archived": true]]]),
        ("empty list", ["changes": []]),
        ("duplicate task", ["changes": [["action": "move", "taskId": "a", "date": "2030-03-06"], ["action": "postpone", "taskId": "a", "date": "2030-03-07"]]]),
        ("past date", ["changes": [["action": "postpone", "taskId": "a", "date": "2020-01-01"]]]),
        ("blank title", ["changes": [["action": "create", "title": "   "]]]),
        ("multi-line title", ["changes": [["action": "create", "title": "a\nb"]]]),
        ("boolean estimate", ["changes": [["action": "create", "title": "a", "estimateMinutes": true]]]),
        ("estimate out of range", ["changes": [["action": "create", "title": "a", "estimateMinutes": 2000]]]),
        ("too many changes", ["changes": Array(repeating: ["action": "create", "title": "a"], count: 51)]),
        ("long title", ["changes": [["action": "create", "title": String(repeating: "x", count: 201)]]]),
    ]
    for (name, arguments) in rejected {
        let result = try await call(port, token: token, "propose_tasks", arguments)
        try checks.expect("propose_tasks rejects " + name, isToolError(result) && !toolText(result).isEmpty)
    }
    try checks.expect("rejected task proposals never reach the callback", recorder.proposals.value.count == 1)

    // propose_plan
    let plan = try await call(port, token: token, "propose_plan", ["date": "2030-03-04", "blocks": [
        ["title": "Memoria", "start": "15:00", "end": "16:30", "taskId": "todoist:1"],
        ["title": "Correo", "start": "16:30", "end": "17:00"],
        ["title": "Lectura", "start": "23:00", "end": "24:00"],
    ]])
    try checks.expect("a valid plan reaches the proposal callback", !isToolError(plan) && recorder.proposals.value.count == 2
                      && recorder.proposals.value[1].content == .plan(date: MCPDate("2030-03-04")!, blocks: [
                        MCPPlannedBlock(title: "Memoria", start: MCPTime("15:00")!, end: MCPTime("16:30")!, taskID: "todoist:1"),
                        MCPPlannedBlock(title: "Correo", start: MCPTime("16:30")!, end: MCPTime("17:00")!),
                        MCPPlannedBlock(title: "Lectura", start: MCPTime("23:00")!, end: MCPTime("24:00")!)]))
    let badPlans: [(String, [String: Any])] = [
        ("overlap", ["date": "2030-03-04", "blocks": [["title": "A", "start": "09:00", "end": "10:00"], ["title": "B", "start": "09:30", "end": "11:00"]]]),
        ("end before start", ["date": "2030-03-04", "blocks": [["title": "A", "start": "10:00", "end": "09:00"]]]),
        ("too short", ["date": "2030-03-04", "blocks": [["title": "A", "start": "10:00", "end": "10:02"]]]),
        ("start at 24:00", ["date": "2030-03-04", "blocks": [["title": "A", "start": "24:00", "end": "24:00"]]]),
        ("bad time", ["date": "2030-03-04", "blocks": [["title": "A", "start": "9:00", "end": "10:00"]]]),
        ("past day", ["date": "2020-03-04", "blocks": [["title": "A", "start": "09:00", "end": "10:00"]]]),
        ("missing date", ["blocks": [["title": "A", "start": "09:00", "end": "10:00"]]]),
        ("event id field", ["date": "2030-03-04", "blocks": [["title": "A", "start": "09:00", "end": "10:00", "eventId": "event:1"]]]),
    ]
    for (name, arguments) in badPlans {
        let result = try await call(port, token: token, "propose_plan", arguments)
        try checks.expect("propose_plan rejects " + name, isToolError(result))
    }
    recorder.failProposals.update { $0 = true }
    let unreachable = try await call(port, token: token, "propose_plan", ["date": "2030-03-04", "blocks": [["title": "A", "start": "09:00", "end": "10:00"]]])
    recorder.failProposals.update { $0 = false }
    try checks.expect("a failing sink tells the agent nothing changed", isToolError(unreachable) && toolText(unreachable).contains("no se ha cambiado nada"))
    try checks.expect("only valid proposals were delivered", recorder.proposals.value.count == 2)

    // JSON-RPC errors
    let unknownTool = try await rpc(port, token: token, "tools/call", ["name": "delete_task", "arguments": [:]])
    let unknownMethod = try await rpc(port, token: token, "resources/list")
    let broken = try await post(port, token: token, json: Data("{\"jsonrpc\":\"2.0\",".utf8))
    let batch = try await post(port, token: token, json: Data("[\(String(decoding: rpcBody("ping"), as: UTF8.self))]".utf8))
    let wrongVersion = try await post(port, token: token, json: Data("{\"jsonrpc\":\"1.0\",\"id\":3,\"method\":\"ping\"}".utf8))
    try checks.expect("unknown tool is -32602", unknownTool.status == 200 && unknownTool.errorCode == -32602)
    try checks.expect("unknown method is -32601", unknownMethod.errorCode == -32601)
    try checks.expect("invalid JSON is 400 with -32700", broken.status == 400 && broken.errorCode == -32700)
    try checks.expect("batches are 400 with -32600", batch.status == 400 && batch.errorCode == -32600)
    try checks.expect("non 2.0 messages are invalid requests", wrongVersion.status == 400 && wrongVersion.errorCode == -32600)

    // Transport security
    let pingBody = rpcBody("ping")
    let noToken = try await post(port, token: nil, json: pingBody)
    let wrongToken = try await post(port, token: String(token.reversed()), json: pingBody)
    let prefix = try await post(port, token: String(token.dropLast()), json: pingBody)
    let longer = try await post(port, token: token + "x", json: pingBody)
    let basic = try await post(port, token: nil, json: pingBody, extra: [("Authorization", "Basic " + token)])
    try checks.expect("missing token is 401 with a Bearer challenge", noToken.status == 401 && noToken.headers["www-authenticate"]?.hasPrefix("Bearer") == true)
    try checks.expect("wrong, truncated, extended or non-bearer tokens are 401",
                      [wrongToken, prefix, longer, basic].allSatisfy { $0.status == 401 })
    let lowercaseScheme = try await post(port, token: nil, json: pingBody, extra: [("Authorization", "bearer " + token)])
    try checks.expect("the bearer scheme is case-insensitive", lowercaseScheme.status == 200)
    let foreignOrigin = try await post(port, token: token, json: pingBody, extra: [("Origin", "https://evil.example")])
    let otherPortOrigin = try await post(port, token: token, json: pingBody, extra: [("Origin", "http://localhost:3000")])
    let nullOrigin = try await post(port, token: token, json: pingBody, extra: [("Origin", "null")])
    let ownOrigin = try await post(port, token: token, json: pingBody, extra: [("Origin", "http://localhost:\(port)")])
    try checks.expect("foreign, other-port and null origins are 403", [foreignOrigin, otherPortOrigin, nullOrigin].allSatisfy { $0.status == 403 })
    try checks.expect("the server's own origin is accepted", ownOrigin.status == 200)
    let rebound = try await post(port, token: token, json: pingBody, replacing: ["Host": "evil.example:\(port)"])
    let localhost = try await post(port, token: token, json: pingBody, replacing: ["Host": "localhost:\(port)"])
    let noHost = try await send(port, request(port, headers: standardHeaders(port, token: token, length: pingBody.count).filter { $0.0 != "Host" }, body: pingBody))
    try checks.expect("a rebinding Host or a missing Host is 403, even with the token", rebound.status == 403 && noHost.status == 403)
    try checks.expect("localhost Host is accepted", localhost.status == 200)

    let readsBeforeHuge = recorder.reads.value.count
    let hugeArguments = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 9, "method": "tools/call",
        "params": ["name": "get_day", "arguments": ["date": "2030-03-04", "padding": String(repeating: "x", count: 200_000)]]])
    let huge = try await post(port, token: token, json: hugeArguments)
    let declaredHuge = try await send(port, request(port, headers: standardHeaders(port, token: token, length: 50_000_000), body: Data(repeating: 0x20, count: 65_536)))
    try checks.expect("a body over the limit is 413 and never processed", huge.status == 413 && declaredHuge.status == 413
                      && recorder.reads.value.count == readsBeforeHuge)
    let bigHeaders = try await post(port, token: token, json: pingBody, extra: [("X-Padding", String(repeating: "y", count: 20_000))])
    try checks.expect("oversized headers are 431", bigHeaders.status == 431)
    let get = try await send(port, request(port, method: "GET", headers: standardHeaders(port, token: token, length: 0), body: Data()))
    let wrongPath = try await send(port, request(port, path: "/other", headers: standardHeaders(port, token: token, length: pingBody.count), body: pingBody))
    let wrongType = try await post(port, token: token, json: pingBody, replacing: ["Content-Type": "text/plain"])
    let wrongProtocol = try await post(port, token: token, json: pingBody, extra: [("MCP-Protocol-Version", "1999-01-01")])
    let noLength = try await send(port, request(port, headers: standardHeaders(port, token: token, length: 0).filter { $0.0 != "Content-Length" }, body: Data()))
    try checks.expect("GET is 405 (no SSE stream) and other paths are 404", get.status == 405 && get.headers["allow"] == "POST" && wrongPath.status == 404)
    try checks.expect("non-JSON bodies are 415, unknown protocol versions 400, missing length 411",
                      wrongType.status == 415 && wrongProtocol.status == 400 && noLength.status == 411)

    // Rotation
    let rotated = try MCPTokenStore(directory: root.appendingPathComponent("mcp-config/nested")).rotate()
    server.replaceToken(rotated)
    let oldToken = try await post(port, token: token, json: pingBody)
    let newToken = try await post(port, token: rotated, json: pingBody)
    try checks.expect("after rotation the old token is 401 and the new one works", oldToken.status == 401 && newToken.status == 200)

    // Stopping
    server.stop()
    var refused = false
    do { _ = try await send(port, request(port, headers: standardHeaders(port, token: rotated, length: pingBody.count), body: pingBody), timeout: 2) }
    catch ClientError.refused { refused = true }
    try checks.expect("stop closes the listener (connection refused)", refused)
}

func limitChecks(_ checks: Checks, token: String) async throws {
    let recorder = Recorder(day: MCPDay())
    let limited = recorder.makeServer(MCPServerConfiguration(port: 0, requestsPerMinute: 3, timeZone: madrid), token: token)
    let limitedPort = try await limited.start()
    defer { limited.stop() }
    var statuses: [Int] = []
    for _ in 0..<4 { statuses.append(try await rpc(limitedPort, token: token, "ping").status) }
    let throttled = try await rpc(limitedPort, token: token, "ping")
    try checks.expect("requests over the per-minute limit are 429 with Retry-After",
                      statuses == [200, 200, 200, 429] && throttled.headers["retry-after"].flatMap(Int.init).map { $0 >= 1 && $0 <= 60 } == true)
    limited.stop()

    // A just-freed port can be taken by another process between stop and start; try a few free ports.
    var candidate = limitedPort, fixed: MCPServer?, rebound: UInt16 = 0
    for _ in 0..<5 where fixed == nil {
        let server = recorder.makeServer(MCPServerConfiguration(port: candidate, timeZone: madrid), token: token)
        if let bound = try? await server.start() { fixed = server; rebound = bound; break }
        server.stop()
        let probe = recorder.makeServer(MCPServerConfiguration(port: 0), token: token)
        candidate = try await probe.start()
        probe.stop()
    }
    guard let fixed else { throw Failure("no fixed port could be bound") }
    defer { fixed.stop() }
    let port = candidate
    let fixedPing = try await rpc(port, token: token, "ping")
    try checks.expect("a fixed configured port is honoured", rebound == port && fixedPing.status == 200)
    let clash = recorder.makeServer(MCPServerConfiguration(port: port, timeZone: madrid), token: token)
    var clashed = false
    do { _ = try await clash.start() } catch { clashed = true }
    clash.stop()
    try checks.expect("a busy port fails to start instead of sharing it", clashed)
    let weak = recorder.makeServer(MCPServerConfiguration(port: 0), token: "short")
    var weakRefused = false
    do { _ = try await weak.start() } catch MCPServerError.weakToken { weakRefused = true }
    try checks.expect("a weak token cannot start the server", weakRefused)
    fixed.stop()
    let leftover = try? await send(port, rpcBody("ping"), timeout: 2)
    try checks.expect("no server is left listening", leftover == nil)
}

/// The module can only read through its closure and hand proposals to its sink: no product dependencies,
/// no outbound connections, no HTTP client, no Keychain writes.
func isolationChecks(_ checks: Checks) throws {
    let module = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: module.appendingPathComponent("module.json"))) as? [String: Any]
    try checks.expect("manifest has no module dependencies (Sync, Tasks or Calendar)", (manifest?["dependencies"] as? [String])?.isEmpty == true)
    let sources = FileManager.default.enumerator(at: module, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        .filter { $0.pathExtension == "swift" && !$0.pathComponents.contains("tests") }
    let text = try sources.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    try checks.expect("production sources were found", sources.count >= 4 && text.contains("final class MCPServer"))
    for forbidden in ["URLSession", "NWConnection(", "SecItemAdd", "SecItemUpdate", "SecItemDelete", "Process(", "NSWorkspace"] {
        try checks.expect("production never uses " + forbidden, !text.contains(forbidden))
    }
}
