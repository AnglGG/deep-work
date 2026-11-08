import Foundation
import Network
import DeepWorkMCP

final class Checks: @unchecked Sendable {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ condition: @autoclosure () throws -> Bool) throws {
        let result = try condition()
        values.append(["name": name, "passed": result])
        if !result { throw NSError(domain: name, code: 1) }
    }
}

final class Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.lock(); defer { lock.unlock() }; return stored }
    func update(_ change: (inout Value) -> Void) { lock.lock(); change(&stored); lock.unlock() }
}

struct Failure: Error, CustomStringConvertible { let description: String; init(_ text: String) { description = text } }

/// Every call the server makes outward. The server only receives a reader and a proposal sink, so this is all it can do.
final class Recorder: @unchecked Sendable {
    let reads = Box<[MCPDate]>([]), proposals = Box<[MCPProposal]>([])
    let failReads = Box(false), failProposals = Box(false)
    let day: MCPDay
    init(day: MCPDay) { self.day = day }

    func makeServer(_ configuration: MCPServerConfiguration, token: String) -> MCPServer {
        MCPServer(configuration: configuration, token: token, readDay: { date in
            self.reads.update { $0.append(date) }
            if self.failReads.value { throw Failure("source unavailable: secret detail") }
            return self.day
        }, propose: { proposal in
            if self.failProposals.value { throw Failure("sink unavailable") }
            self.proposals.update { $0.append(proposal) }
        })
    }
}

let madrid = TimeZone(identifier: "Europe/Madrid")!

func moment(_ text: String) -> Date {
    let formatter = ISO8601DateFormatter()
    return formatter.date(from: text)!
}

func sampleDay() -> MCPDay {
    MCPDay(
        tasks: [MCPTask(id: "todoist:1", title: "Escribir memoria", source: "Todoist", project: "Universidad",
                        due: MCPDate("2030-03-04"), estimateMinutes: 90),
                MCPTask(id: "notion:budgy:7", title: "Revisar presupuesto", source: "Notion Budgy", completed: true)],
        blocks: [MCPBlock(id: "block:1", title: "Memoria", start: moment("2030-03-04T08:00:00Z"), end: moment("2030-03-04T09:30:00Z"), taskID: "todoist:1")],
        events: [MCPEvent(id: "event:1", title: "Clase", start: moment("2030-03-04T11:00:00Z"), end: moment("2030-03-04T12:00:00Z"), calendar: "Universidad")],
        routines: [MCPRoutine(id: "routine:gym", title: "Gimnasio", start: moment("2030-03-04T17:00:00Z"), end: moment("2030-03-04T18:00:00Z"))],
        sessions: [MCPSession(id: "session:1", title: "Memoria", start: moment("2030-03-04T08:05:00Z"), end: moment("2030-03-04T09:20:00Z"),
                              taskID: "todoist:1", blockID: "block:1")])
}

// MARK: Raw loopback HTTP client (exact bytes, so Host/Origin/size attacks can be expressed)

struct Reply {
    let status: Int, headers: [String: String], body: Data
    var json: [String: Any] { ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any]) ?? [:] }
    var result: [String: Any] { json["result"] as? [String: Any] ?? [:] }
    var errorCode: Int? { (json["error"] as? [String: Any])?["code"] as? Int }
}

enum ClientError: Error { case refused, timeout(String), malformed }

func send(_ port: UInt16, _ raw: Data, timeout: TimeInterval = 5) async throws -> Reply {
    let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    let queue = DispatchQueue(label: "mcp-test-client")
    let data: Data = try await withCheckedThrowingContinuation { continuation in
        let settled = Box(false)
        let received = Box(Data())
        func settle(_ result: Result<Data, Error>) {
            var first = false
            settled.update { if !$0 { $0 = true; first = true } }
            guard first else { return }
            connection.cancel()
            continuation.resume(with: result)
        }
        func read() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { chunk, _, complete, error in
                if let chunk { received.update { $0.append(chunk) } }
                if complete || error != nil { settle(received.value.isEmpty && error != nil ? .failure(ClientError.refused) : .success(received.value)) }
                else { read() }
            }
        }
        let reached = Box("setup")
        connection.stateUpdateHandler = { state in
            reached.update { $0 = "\(state)" }
            switch state {
            case .ready:
                connection.send(content: raw, completion: .contentProcessed { _ in })
                read()
            case .waiting, .failed: settle(.failure(ClientError.refused))
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) {
            settle(.failure(ClientError.timeout("state \(reached.value), \(received.value.count) bytes: " + String(decoding: raw.prefix(80), as: UTF8.self))))
        }
    }
    guard let split = data.range(of: Data("\r\n\r\n".utf8)), let head = String(data: data[..<split.lowerBound], encoding: .utf8) else { throw ClientError.malformed }
    var lines = head.components(separatedBy: "\r\n")
    let status = Int(lines.removeFirst().split(separator: " ")[1]) ?? 0
    var headers: [String: String] = [:]
    for line in lines { if let colon = line.firstIndex(of: ":") { headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) } }
    return Reply(status: status, headers: headers, body: Data(data[split.upperBound...]))
}

func request(_ port: UInt16, method: String = "POST", path: String = "/mcp", headers: [(String, String)], body: Data) -> Data {
    var text = "\(method) \(path) HTTP/1.1\r\n"
    for (name, value) in headers { text += "\(name): \(value)\r\n" }
    return Data((text + "\r\n").utf8) + body
}

func standardHeaders(_ port: UInt16, token: String?, length: Int) -> [(String, String)] {
    var headers = [("Host", "127.0.0.1:\(port)"), ("Content-Type", "application/json"),
                   ("Accept", "application/json, text/event-stream"), ("Content-Length", String(length))]
    if let token { headers.append(("Authorization", "Bearer " + token)) }
    return headers
}

func post(_ port: UInt16, token: String?, json: Data, extra: [(String, String)] = [], replacing: [String: String] = [:]) async throws -> Reply {
    var headers = standardHeaders(port, token: token, length: json.count).map { pair in (pair.0, replacing[pair.0] ?? pair.1) }
    headers += extra
    return try await send(port, request(port, headers: headers, body: json))
}

func rpcBody(_ method: String, _ params: [String: Any]? = nil, id: Any? = 1) -> Data {
    var message: [String: Any] = ["jsonrpc": "2.0", "method": method]
    if let id { message["id"] = id }
    if let params { message["params"] = params }
    return try! JSONSerialization.data(withJSONObject: message)
}

func rpc(_ port: UInt16, token: String, _ method: String, _ params: [String: Any]? = nil) async throws -> Reply {
    try await post(port, token: token, json: rpcBody(method, params), extra: [("MCP-Protocol-Version", "2025-06-18")])
}

func call(_ port: UInt16, token: String, _ tool: String, _ arguments: [String: Any]) async throws -> [String: Any] {
    let reply = try await rpc(port, token: token, "tools/call", ["name": tool, "arguments": arguments])
    guard reply.status == 200 else { throw Failure("tools/call \(tool) returned HTTP \(reply.status)") }
    return reply.result
}

func isToolError(_ result: [String: Any]) -> Bool { result["isError"] as? Bool == true }

func toolText(_ result: [String: Any]) -> String {
    ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
}
