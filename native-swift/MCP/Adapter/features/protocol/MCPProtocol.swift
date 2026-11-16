import Foundation

struct MCPHandlers: Sendable {
    let readDay: @Sendable (MCPDate) async throws -> MCPDay
    let propose: @Sendable (MCPProposal) async throws -> Void
    let timeZone: TimeZone
    let now: @Sendable () -> Date
}

enum RPCOutcome: Equatable {
    case reply(status: Int, body: Data)
    /// Notifications and client responses: HTTP 202 without body.
    case accepted
}

/// JSON-RPC 2.0 over MCP for one POSTed message; stateless (no sessions, no server-initiated requests).
struct MCPProtocol: Sendable {
    static let versions = ["2025-11-25", "2025-06-18", "2025-03-26"]
    let handlers: MCPHandlers

    func handle(_ body: Data) async -> RPCOutcome {
        guard let message = try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed]) else {
            return error(nil, -32700, "Parse error", status: 400)
        }
        guard let object = message as? [String: Any] else {
            return error(nil, -32600, message is [Any] ? "Batches are not supported" : "Invalid Request", status: 400)
        }
        guard object["jsonrpc"] as? String == "2.0" else { return error(validID(object["id"]), -32600, "Invalid Request", status: 400) }
        guard let method = object["method"] as? String else {
            // A response to a request this server never sends; acknowledge and ignore.
            return object["result"] != nil || object["error"] != nil ? .accepted : error(validID(object["id"]), -32600, "Invalid Request", status: 400)
        }
        guard let rawID = object["id"] else { return .accepted }
        guard let id = validID(rawID) else { return error(nil, -32600, "Invalid Request: id must be a string or an integer", status: 400) }
        let params = object["params"] ?? [String: Any]()
        guard let parameters = params as? [String: Any] else { return error(id, -32602, "Invalid params") }
        switch method {
        case "initialize":
            let requested = parameters["protocolVersion"] as? String
            let version = requested.flatMap { Self.versions.contains($0) ? $0 : nil } ?? Self.versions[0]
            return result(id, [
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "deep-work", "title": "Deep Work", "version": "1.0.0"],
                "instructions": "Lee el día con get_day. Para crear, mover o aplazar tareas usa propose_tasks y para bloques propose_plan: todo llega como propuesta que Ángel confirma en Deep Work; este servidor nunca escribe en Google, Todoist ni Notion y no puede borrar ni archivar.",
            ])
        case "ping": return result(id, [:])
        case "tools/list": return result(id, ["tools": MCPTools.list])
        case "tools/call":
            guard let name = parameters["name"] as? String else { return error(id, -32602, "Invalid params: name is required") }
            let arguments = parameters["arguments"] ?? [String: Any]()
            guard let values = arguments as? [String: Any] else { return error(id, -32602, "Invalid params: arguments must be an object") }
            guard ["get_day", "propose_tasks", "propose_plan"].contains(name) else { return error(id, -32602, "Unknown tool: " + name) }
            return result(id, await call(name, values))
        default:
            return error(id, -32601, "Method not found")
        }
    }

    private func call(_ name: String, _ arguments: [String: Any]) async -> [String: Any] {
        let today = MCPDate(handlers.now(), timeZone: handlers.timeZone)
        do {
            switch name {
            case "get_day":
                let date = try MCPTools.dayArgument(arguments, today: today)
                let day: MCPDay
                do { day = try await handlers.readDay(date) } catch { return toolError("No se pudo leer el día \(date) en Deep Work.") }
                return toolResult(MCPTools.dayJSON(day, date: date, timeZone: handlers.timeZone))
            case "propose_tasks":
                let input = try MCPTools.taskChanges(arguments, today: today)
                return await deliver(input.summary, .tasks(input.changes), count: input.changes.count)
            default:
                let input = try MCPTools.plan(arguments, today: today)
                return await deliver(input.summary, .plan(date: input.date, blocks: input.blocks), count: input.blocks.count)
            }
        } catch let invalid as ToolInputError {
            return toolError(invalid.message)
        } catch {
            return toolError("Petición no válida.")
        }
    }

    private func deliver(_ summary: String?, _ content: MCPProposal.Content, count: Int) async -> [String: Any] {
        let proposal = MCPProposal(id: UUID(), receivedAt: handlers.now(), summary: summary, content: content)
        do { try await handlers.propose(proposal) } catch { return toolError("Deep Work no pudo recibir la propuesta; no se ha cambiado nada.") }
        return toolResult(["proposalId": proposal.id.uuidString, "status": "pending_confirmation", "items": count],
                          text: "Propuesta \(proposal.id.uuidString) enviada a Deep Work con \(count) elemento(s). Ángel debe confirmarla; no se ha cambiado nada en Google, Todoist ni Notion.")
    }

    private func toolResult(_ structured: [String: Any], text: String? = nil) -> [String: Any] {
        let body = text ?? String(decoding: JSONValue.data(structured), as: UTF8.self)
        return ["content": [["type": "text", "text": body]], "structuredContent": structured, "isError": false]
    }

    private func toolError(_ message: String) -> [String: Any] {
        ["content": [["type": "text", "text": message]], "isError": true]
    }

    private func validID(_ value: Any?) -> Any? {
        guard let value else { return nil }
        if let text = value as? String { return text }
        return JSONValue.integer(value).map { $0 as Any }
    }

    private func result(_ id: Any, _ value: [String: Any]) -> RPCOutcome {
        .reply(status: 200, body: JSONValue.data(["jsonrpc": "2.0", "id": id, "result": value]))
    }

    private func error(_ id: Any?, _ code: Int, _ message: String, status: Int = 200) -> RPCOutcome {
        .reply(status: status, body: JSONValue.data(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]]))
    }
}
