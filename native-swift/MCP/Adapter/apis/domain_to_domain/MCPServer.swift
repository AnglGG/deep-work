import Foundation
import Network

public struct MCPServerConfiguration: Sendable {
    public static let defaultPort: UInt16 = 52_731
    /// Fixed loopback port; 0 lets the system pick one (tests).
    public var port: UInt16
    public var maxBodyBytes: Int, maxHeaderBytes: Int, requestsPerMinute: Int, maxConnections: Int
    public var requestTimeout: TimeInterval
    /// Interprets `YYYY-MM-DD`/`HH:mm` and formats `get_day` times.
    public var timeZone: TimeZone

    public init(port: UInt16 = defaultPort, maxBodyBytes: Int = 256 * 1024, maxHeaderBytes: Int = 16 * 1024,
                requestsPerMinute: Int = 120, maxConnections: Int = 8, requestTimeout: TimeInterval = 10, timeZone: TimeZone = .current) {
        self.port = port; self.maxBodyBytes = maxBodyBytes; self.maxHeaderBytes = maxHeaderBytes
        self.requestsPerMinute = requestsPerMinute; self.maxConnections = maxConnections
        self.requestTimeout = requestTimeout; self.timeZone = timeZone
    }
}

public enum MCPServerError: Error, Equatable {
    case weakToken, alreadyStarted, stopped
    case listener(String)
}

/// Local MCP server (Streamable HTTP, JSON responses, no SSE) bound to 127.0.0.1 only.
/// It reads through `readDay` and hands validated proposals to `propose`; it has no way to write to any origin.
public final class MCPServer: @unchecked Sendable {
    private let configuration: MCPServerConfiguration
    private let rpc: MCPProtocol
    private let queue = DispatchQueue(label: "deep-work.mcp")
    // Everything below is only touched on `queue`.
    private var token: String
    private var listener: NWListener?
    private var boundPort: UInt16 = 0
    private var connections: [Int: Exchange] = [:]
    private var nextExchange = 0
    private var recentRequests: [Date] = []

    public init(configuration: MCPServerConfiguration = MCPServerConfiguration(), token: String,
                readDay: @escaping @Sendable (MCPDate) async throws -> MCPDay,
                propose: @escaping @Sendable (MCPProposal) async throws -> Void) {
        self.configuration = configuration
        self.token = token
        rpc = MCPProtocol(handlers: MCPHandlers(tools: .planner(readDay: readDay, propose: propose), timeZone: configuration.timeZone, now: { Date() }))
    }

    /// The assistant's private server: only the read-only lookups (T3 Code threads, Notion meetings), no planner tools.
    public init(configuration: MCPServerConfiguration, token: String, lookup: @escaping @Sendable (MCPLookup) async -> MCPLookupAnswer) {
        self.configuration = configuration
        self.token = token
        rpc = MCPProtocol(handlers: MCPHandlers(tools: .lookup(lookup), timeZone: configuration.timeZone, now: { Date() }))
    }

    deinit { listener?.cancel(); connections.values.forEach { $0.connection.cancel() } }

    /// Starts listening and returns the bound port.
    public func start() async throws -> UInt16 {
        let current = queue.sync { token }
        guard MCPTokenStore.isWellFormed(current) else { throw MCPServerError.weakToken }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: configuration.port) ?? .any)
        parameters.acceptLocalOnly = true
        parameters.requiredInterfaceType = .loopback
        let listener: NWListener
        do { listener = try NWListener(using: parameters) } catch { throw MCPServerError.listener(String(describing: error)) }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.listener == nil else { continuation.resume(throwing: MCPServerError.alreadyStarted); return }
                self.listener = listener
                var pending: CheckedContinuation<UInt16, Error>? = continuation
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.boundPort = listener?.port?.rawValue ?? 0
                        pending?.resume(returning: self.boundPort); pending = nil
                    case .failed(let error), .waiting(let error):
                        pending?.resume(throwing: MCPServerError.listener(String(describing: error))); pending = nil
                        self.stopOnQueue()
                    case .cancelled:
                        pending?.resume(throwing: MCPServerError.stopped); pending = nil
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                listener.start(queue: self.queue)
            }
        }
    }

    /// Switches to a rotated token; requests with the previous one get 401 from now on.
    public func replaceToken(_ token: String) { queue.sync { self.token = token } }

    /// Stops listening and closes every open connection.
    public func stop() { queue.sync { stopOnQueue() } }

    private func stopOnQueue() {
        listener?.cancel(); listener = nil
        for exchange in connections.values { exchange.connection.cancel() }
        connections.removeAll()
    }

    // MARK: Connections

    private final class Exchange: @unchecked Sendable { // confined to `queue`
        enum Phase { case receiving, processing, done }
        let connection: NWConnection, id: Int
        var buffer = Data(), head: HTTPHead?, headLength = 0, bodyLength = 0, phase = Phase.receiving
        init(_ connection: NWConnection, id: Int) { self.connection = connection; self.id = id }
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < configuration.maxConnections, Self.isLoopback(connection.endpoint) else { connection.cancel(); return }
        nextExchange += 1
        let exchange = Exchange(connection, id: nextExchange)
        let id = exchange.id
        connections[id] = exchange
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.connections[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + configuration.requestTimeout) { [weak self, weak exchange] in
            guard let self, let exchange, exchange.phase == .receiving else { return }
            self.finish(exchange, .refusal(408, "Request timeout"))
        }
        receive(exchange)
    }

    private func receive(_ exchange: Exchange) {
        exchange.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            guard let self else { return }
            let ended = complete || error != nil
            switch exchange.phase {
            case .receiving:
                if let data { exchange.buffer.append(data) }
                self.advance(exchange)
                if exchange.phase == .receiving && ended {
                    exchange.connection.cancel(); self.connections[exchange.id] = nil
                } else if !ended { self.receive(exchange) }
            case .processing:
                if !ended { self.receive(exchange) }
            case .done:
                // Draining after an early answer, so the client reads it instead of a reset.
                if ended { exchange.connection.cancel() } else { self.receive(exchange) }
            }
        }
    }

    private func advance(_ exchange: Exchange) {
        if exchange.head == nil {
            guard let end = exchange.buffer.range(of: HTTPHead.terminator) else {
                if exchange.buffer.count > configuration.maxHeaderBytes { finish(exchange, .refusal(431, "Headers too large")) }
                return
            }
            guard end.upperBound <= configuration.maxHeaderBytes else { finish(exchange, .refusal(431, "Headers too large")); return }
            guard let head = HTTPHead(exchange.buffer.subdata(in: exchange.buffer.startIndex..<end.lowerBound)) else {
                finish(exchange, .refusal(400, "Malformed HTTP request")); return
            }
            switch gate(head) {
            case .refuse(let response): finish(exchange, response); return
            case .read(let length): exchange.head = head; exchange.headLength = end.upperBound; exchange.bodyLength = length
            }
        }
        guard exchange.buffer.count - exchange.headLength >= exchange.bodyLength else { return }
        let start = exchange.buffer.startIndex + exchange.headLength
        let body = exchange.buffer.subdata(in: start..<start + exchange.bodyLength)
        exchange.phase = .processing
        let rpc = self.rpc
        Task {
            let outcome = await rpc.handle(body)
            self.queue.async {
                switch outcome {
                case .accepted: self.finish(exchange, HTTPResponse(status: 202))
                case .reply(let status, let data): self.finish(exchange, .json(status, data))
                }
            }
        }
    }

    private func finish(_ exchange: Exchange, _ response: HTTPResponse) {
        guard exchange.phase != .done, connections[exchange.id] != nil else { return }
        exchange.phase = .done
        exchange.buffer = Data()
        connections[exchange.id] = nil
        let connection = exchange.connection
        connection.send(content: response.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
        queue.asyncAfter(deadline: .now() + 1) { connection.cancel() }
    }

    // MARK: Request gate (order: rebinding, rate, token, route, protocol, size)

    private enum Gate { case refuse(HTTPResponse), read(Int) }

    private func gate(_ head: HTTPHead) -> Gate {
        let authorities: Set<String> = ["127.0.0.1:\(boundPort)", "localhost:\(boundPort)"]
        guard let host = head.headers["host"]?.lowercased(), authorities.contains(host) else { return .refuse(.refusal(403, "Host not allowed")) }
        if let origin = head.headers["origin"]?.lowercased(), !authorities.contains(where: { origin == "http://" + $0 }) {
            return .refuse(.refusal(403, "Origin not allowed"))
        }
        let now = Date()
        recentRequests.removeAll { now.timeIntervalSince($0) >= 60 }
        guard recentRequests.count < configuration.requestsPerMinute else {
            let wait = max(1, Int((60 - now.timeIntervalSince(recentRequests[0])).rounded(.up)))
            return .refuse(.refusal(429, "Too many requests", headers: [("Retry-After", String(wait))]))
        }
        recentRequests.append(now)
        guard let authorization = head.headers["authorization"], authorization.count > 7,
              authorization.prefix(7).lowercased() == "bearer ", constantTimeEqual(String(authorization.dropFirst(7)), token) else {
            return .refuse(.refusal(401, "Missing or invalid token", headers: [("WWW-Authenticate", "Bearer realm=\"deep-work\"")]))
        }
        guard head.path == "/mcp" else { return .refuse(.refusal(404, "Not found")) }
        guard head.method == "POST" else { return .refuse(.refusal(405, "Only POST is supported; this server does not offer SSE streams", headers: [("Allow", "POST")])) }
        if let version = head.headers["mcp-protocol-version"], !MCPProtocol.versions.contains(version) {
            return .refuse(.refusal(400, "Unsupported MCP-Protocol-Version"))
        }
        guard head.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else {
            return .refuse(.refusal(415, "Content-Type must be application/json"))
        }
        if let accept = head.headers["accept"]?.lowercased(), !["application/json", "application/*", "*/*"].contains(where: accept.contains) {
            return .refuse(.refusal(406, "Responses are application/json"))
        }
        guard head.headers["transfer-encoding"] == nil else { return .refuse(.refusal(501, "Chunked bodies are not supported")) }
        guard let declared = head.headers["content-length"], declared.allSatisfy(\.isASCII), declared.allSatisfy(\.isNumber), !declared.isEmpty else {
            return .refuse(.refusal(411, "Content-Length required"))
        }
        guard declared.count <= 12, let length = Int(declared), length <= configuration.maxBodyBytes else {
            return .refuse(.refusal(413, "Body larger than \(configuration.maxBodyBytes) bytes"))
        }
        return .read(length)
    }

    private static func isLoopback(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let address): return address.isLoopback
        case .ipv6(let address): return address.isLoopback || address.asIPv4?.isLoopback == true
        default: return false
        }
    }
}
