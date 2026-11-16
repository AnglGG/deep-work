import Foundation

public enum AssistantAvailability: Equatable, Sendable {
    case available
    case unavailable(AssistantUnavailable)
}

/// Runs the locally installed Claude Code CLI fully isolated (no tools, no MCP, no settings, no CLAUDE.md, no session
/// files, empty working directory), as measured in docs/ORGANIZER-VERIFICATION.md «IA local aislada».
/// Its output is untrusted data: only `ProposalParser` turns it into proposals; nothing here writes anywhere.
public final class ClaudeRunner: Sendable {
    public static let tokenPath = ".config/deep-work/claude-oauth-token"

    let process: AssistantProcess
    let home: URL
    let binaries: [URL]
    let temporaryDirectory: URL
    let timeout: TimeInterval

    public init(process: AssistantProcess = SystemAssistantProcess(),
                home: URL = FileManager.default.homeDirectoryForCurrentUser, binaries: [URL]? = nil,
                temporaryDirectory: URL = FileManager.default.temporaryDirectory, timeout: TimeInterval = 90) {
        self.process = process
        self.home = home
        self.temporaryDirectory = temporaryDirectory
        self.timeout = timeout
        self.binaries = binaries ?? [URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
                                     home.appendingPathComponent(".local/bin/claude"),
                                     URL(fileURLWithPath: "/usr/local/bin/claude")]
    }

    /// The exact launch arguments. The user turn goes through stdin, so no variadic flag can swallow it.
    public static func arguments(systemPrompt: String) -> [String] {
        ["-p", "--model", "haiku", "--tools", "", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#, "--setting-sources", "",
         "--no-session-persistence", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
         "--system-prompt", systemPrompt]
    }

    /// Cheap local check for the «IA no disponible» state; an expired token is only known after a call.
    public func availability() -> AssistantAvailability {
        do {
            _ = try binary()
            _ = try token()
            return .available
        } catch {
            return .unavailable(error as? AssistantUnavailable ?? .failed(error.localizedDescription))
        }
    }

    /// Sends one turn. `onToken` receives text as it streams; `onThinking` fires once, when the model starts reasoning
    /// (it reasons for seconds before its first word). Throws `AssistantUnavailable`, or `CancellationError`
    /// when the calling task is cancelled (the CLI is terminated either way).
    public func send(flow: AssistantFlow, context: AssistantContext, messages: [AssistantMessage],
                     onToken: @escaping @Sendable (String) -> Void,
                     onThinking: @escaping @Sendable () -> Void = {}) async throws -> AssistantReply {
        guard context.flow == flow else { throw AssistantUnavailable.failed("el contexto es de otro flujo") }
        let executable = try binary(), token = try token()
        let directory = temporaryDirectory.appendingPathComponent("deep-work-assistant-" + UUID().uuidString,
                                                                  isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        var environment = ["HOME": home.path, "LANG": "en_US.UTF-8", "CLAUDE_CODE_OAUTH_TOKEN": token,
                           "PATH": executable.deletingLastPathComponent().path + ":/usr/bin:/bin:/usr/sbin:/sbin"]
        if let tmp = ProcessInfo.processInfo.environment["TMPDIR"] { environment["TMPDIR"] = tmp }
        let launch = AssistantLaunch(executable: executable,
                                     arguments: Self.arguments(systemPrompt: AssistantPrompt.system(for: flow)),
                                     environment: environment, directory: directory,
                                     input: Data(AssistantPrompt.user(context: context, messages: messages).utf8))
        let stream = StreamState(onToken: onToken, onThinking: onThinking)
        let result = try await run(launch, stream: stream)
        let outcome = stream.finish()
        if outcome.isolationBroken { throw AssistantUnavailable.failed("Claude Code no se ha lanzado aislado") }
        func detail(_ text: String) -> String {
            String(text.replacingOccurrences(of: token, with: "…").trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(300))
        }
        if let error = outcome.error {
            throw Self.authFailure(error) ? AssistantUnavailable.tokenExpired
                : AssistantUnavailable.failed(detail(error))
        }
        guard result.status == 0, let text = outcome.text else {
            if Self.authFailure(result.standardError) { throw AssistantUnavailable.tokenExpired }
            let message = detail(result.standardError)
            throw AssistantUnavailable.failed(message.isEmpty ? "código \(result.status)" : message)
        }
        return ProposalParser.parse(text, context: context)
    }

    /// Runs the CLI against the timeout; whichever finishes first cancels the other.
    func run(_ launch: AssistantLaunch, stream: StreamState) async throws -> AssistantProcessResult {
        let process = self.process, timeout = self.timeout
        let result = try await withThrowingTaskGroup(of: AssistantProcessResult?.self) { group in
            group.addTask { try await process.run(launch) { stream.consume($0) } }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
        try Task.checkCancellation()
        guard let result else { throw AssistantUnavailable.timedOut }
        return result
    }

    func binary() throws -> URL {
        guard let found = binaries.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw AssistantUnavailable.cliMissing
        }
        return found
    }

    func token() throws -> String {
        let path = home.appendingPathComponent(Self.tokenPath).path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let data = FileManager.default.contents(atPath: path) else { throw AssistantUnavailable.tokenMissing }
        if let mode = attributes[.posixPermissions] as? Int, mode & 0o077 != 0 {
            throw AssistantUnavailable.tokenInsecure
        }
        let token = (String(bytes: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AssistantUnavailable.tokenMissing }
        return token
    }

    static func authFailure(_ text: String) -> Bool {
        let lower = text.lowercased()
        return ["authentication_error", "invalid api key", "/login", "oauth token", "failed to authenticate",
                "session expired", "setup-token", "invalid bearer token"].contains { lower.contains($0) }
    }
}

/// Reads stream-json lines: forwards text deltas, keeps the final result, ignores everything else (tool_use blocks
/// included — the CLI has no tools, and imitations never become actions).
final class StreamState: @unchecked Sendable {
    struct Outcome {
        var text: String?
        var error: String?
        var isolationBroken: Bool
    }
    private let lock = NSLock()
    private let onToken: @Sendable (String) -> Void
    private let onThinking: @Sendable () -> Void
    private var streamed = "", assistantText = "", result: String?, error: String?, isolationBroken = false, thinking = false

    init(onToken: @escaping @Sendable (String) -> Void, onThinking: @escaping @Sendable () -> Void = {}) {
        self.onToken = onToken; self.onThinking = onThinking
    }

    /// Returns false to stop the CLI.
    func consume(_ line: String) -> Bool {
        let parsed = try? JSONSerialization.jsonObject(with: Data(line.utf8))
        guard let object = parsed as? [String: Any] else { return true }
        lock.lock()
        defer { lock.unlock() }
        switch object["type"] as? String {
        case "system" where object["subtype"] as? String == "init":
            let tools = object["tools"] as? [Any] ?? [], servers = object["mcp_servers"] as? [Any] ?? []
            if !tools.isEmpty || !servers.isEmpty {
                isolationBroken = true
                return false
            }
        case "stream_event":
            let event = object["event"] as? [String: Any], delta = event?["delta"] as? [String: Any]
            if event?["type"] as? String == "content_block_delta", delta?["type"] as? String == "text_delta",
               let text = delta?["text"] as? String {
                streamed += text
                onToken(text)
            } else if event?["type"] as? String == "content_block_delta", delta?["type"] as? String == "thinking_delta", !thinking {
                // Only the fact that it reasons; its words are never shown or kept.
                thinking = true
                onThinking()
            }
        case "assistant":
            let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            let texts = content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
            assistantText += texts.joined()
        case "result":
            let text = object["result"] as? String ?? ""
            if object["is_error"] as? Bool == true || object["subtype"] as? String != "success" {
                error = text.isEmpty ? "error de Claude Code" : text
            } else {
                result = text
            }
        default:
            break
        }
        return true
    }

    func finish() -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        let fallback = streamed.isEmpty ? assistantText : streamed
        return Outcome(text: result ?? (fallback.isEmpty ? nil : fallback), error: error,
                       isolationBroken: isolationBroken)
    }
}
