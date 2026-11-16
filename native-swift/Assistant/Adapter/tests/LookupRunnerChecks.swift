import Foundation
import AssistantAdapter
import AssistantDomain

/// With Deep Work's lookups the CLI gets exactly one MCP server, through a private config file, and only its tools.
func lookupRunnerChecks(_ root: URL, _ checks: Checks) async throws {
    let temporary = root.appendingPathComponent("tmp-lookups", isDirectory: true)
    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    let home = try makeHome(root, "lookup-home")
    let access = AssistantToolAccess(url: "http://127.0.0.1:50123/mcp", token: "LOOKUP-SECRET-TOKEN",
                                     tools: ["t3_threads", "t3_search", "t3_thread", "notion_meetings"])
    let allowed = access.allowed
    try checks.expect("The CLI names the lookups under the deep-work server",
                      allowed == ["mcp__deep-work__t3_threads", "mcp__deep-work__t3_search", "mcp__deep-work__t3_thread", "mcp__deep-work__notion_meetings"])
    func initLine(_ tools: [String], _ servers: [String]) -> String {
        json(["type": "system", "subtype": "init", "tools": tools, "mcp_servers": servers.map { ["name": $0, "status": "connected"] }])
    }
    func toolUse(_ name: String) -> String {
        json(["type": "assistant", "message": ["content": [["type": "text", "text": "Miro tus hilos."], ["type": "tool_use", "id": "u1", "name": name, "input": [:]]]]])
    }
    let answer = "Mirado: tus hilos de hoy.\n**Trabajas en la daily de CutMax.**"
    let process = FakeProcess(lines: [initLine(allowed, ["deep-work"]), delta("Miro tus hilos."), toolUse(allowed[0]),
                                      json(["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "u1", "content": "…"]]]]),
                                      delta("Mirado: tus hilos de hoy."), result(answer)])
    let tokens = Box<[String]>([])
    let reply = try await runner(home, process, temporary: temporary, tools: access).send(
        flow: .chat, context: context(.chat),
        messages: [AssistantMessage(role: .user, text: "¿En qué hilos estoy?")]) { token in tokens.update { $0.append(token) } }
    let launch = process.launches.value.first!
    let arguments = launch.arguments
    func value(_ flag: String) -> String? { arguments.firstIndex(of: flag).map { arguments[$0 + 1] } }
    try checks.expect("Built-in tools stay off, settings stay off and MCP stays strict",
                      value("--tools") == "" && value("--setting-sources") == "" && arguments.contains("--strict-mcp-config") && value("--model") == "haiku")
    try checks.expect("Only the lookups are allowed, with a bounded number of turns",
                      value("--allowedTools") == allowed.joined(separator: ",") && value("--max-turns") == String(ClaudeRunner.maxTurns))
    try checks.expect("The launch arguments match the lookups form",
                      arguments == ClaudeRunner.arguments(systemPrompt: AssistantPrompt.system(for: .chat, lookups: true),
                                                          mcpConfig: value("--mcp-config") ?? "", allowed: allowed))
    let config = launch.config
    let parsed = config.flatMap { try? JSONSerialization.jsonObject(with: Data($0.text.utf8)) as? [String: Any] }
    let servers = parsed?["mcpServers"] as? [String: Any], server = servers?["deep-work"] as? [String: Any]
    try checks.expect("The config file names only the deep-work HTTP server with its bearer header",
                      servers?.count == 1 && server?["type"] as? String == "http" && server?["url"] as? String == access.url
                      && (server?["headers"] as? [String: String])?["Authorization"] == "Bearer LOOKUP-SECRET-TOKEN")
    try checks.expect("The config file is mode 600 in a 700 folder outside the empty working directory",
                      config?.mode == 0o600 && config?.folderMode == 0o700 && launch.directoryWasEmpty
                      && !(value("--mcp-config") ?? "").hasPrefix(launch.directory.path))
    try checks.expect("The token never reaches the arguments, stdin or environment",
                      !arguments.joined().contains("LOOKUP-SECRET-TOKEN") && !launch.input.contains("LOOKUP-SECRET-TOKEN")
                      && !launch.environment.values.joined().contains("LOOKUP-SECRET-TOKEN"))
    try checks.expect("The config file is removed after the call",
                      !FileManager.default.fileExists(atPath: value("--mcp-config") ?? "/")
                      && (try FileManager.default.contentsOfDirectory(atPath: temporary.path)).isEmpty)
    try checks.expect("The system prompt describes the read-only lookups instead of forbidding tools",
                      arguments.last?.contains("`t3_search`") == true && arguments.last?.contains("no tienes herramientas") == false)
    try checks.expect("Text after a tool call starts a new paragraph and the final result is the reply",
                      tokens.value == ["Miro tus hilos.", "\n\nMirado: tus hilos de hoy."] && reply.text.contains("Trabajas en la daily de CutMax"))

    // Anything beyond the lookups stops the launch.
    for (name, lines) in [("a built-in tool", [initLine(allowed + ["Bash"], ["deep-work"])]),
                          ("another MCP server", [initLine(allowed, ["deep-work", "t3"])]),
                          ("another server's tool", [initLine(allowed + ["mcp__t3__t3_thread_send"], ["deep-work"])])] {
        let broken = FakeProcess(lines: lines + [result("hola")])
        let error = await throwsUnavailable { _ = try await runner(home, broken, temporary: temporary, tools: access).send(
            flow: .chat, context: context(.chat), messages: []) { _ in } }
        try checks.expect("A launch that reports \(name) stops and fails", error == .failed("Claude Code no se ha lanzado aislado") && broken.stoppedByConsumer.value)
    }
    let plain = FakeProcess(lines: [initLine(["mcp__deep-work__t3_threads"], ["deep-work"]), result("hola")])
    let plainError = await throwsUnavailable { _ = try await runner(home, plain, temporary: temporary).send(
        flow: .chat, context: context(.chat), messages: []) { _ in } }
    try checks.expect("Without lookups even Deep Work's server breaks isolation", plainError == .failed("Claude Code no se ha lanzado aislado"))
    let empty = FakeProcess(lines: [initLine([], []), result("hola")])
    _ = try await runner(home, empty, temporary: temporary, tools: AssistantToolAccess(url: access.url, token: "x", tools: [])).send(
        flow: .chat, context: context(.chat), messages: []) { _ in }
    try checks.expect("An access with no tools launches the isolated form",
                      empty.launches.value.first?.arguments == ClaudeRunner.arguments(systemPrompt: AssistantPrompt.system(for: .chat)))
}
