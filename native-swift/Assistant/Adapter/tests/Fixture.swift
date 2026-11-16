import Foundation
import AssistantAdapter
import AssistantDomain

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

/// Records each launch and replays scripted stdout lines; `hang` waits until cancelled.
final class FakeProcess: AssistantProcess, @unchecked Sendable {
    struct Launch {
        var executable: URL, arguments: [String], environment: [String: String], directory: URL, input: String, directoryWasEmpty: Bool
        /// The `--mcp-config` file as it was while the CLI ran: its contents and mode (nil when the value is inline).
        var config: (text: String, mode: Int, folderMode: Int)?
    }
    let lines: [String], status: Int32, standardError: String, hang: Bool
    let launches = Box<[Launch]>([]), stoppedByConsumer = Box(false), cancelled = Box(false)
    init(lines: [String] = [], status: Int32 = 0, standardError: String = "", hang: Bool = false) {
        self.lines = lines; self.status = status; self.standardError = standardError; self.hang = hang
    }
    func run(_ launch: AssistantLaunch, onLine: @escaping @Sendable (String) -> Bool) async throws -> AssistantProcessResult {
        let empty = (try? FileManager.default.contentsOfDirectory(atPath: launch.directory.path).isEmpty) ?? false
        var config: (text: String, mode: Int, folderMode: Int)?
        if let index = launch.arguments.firstIndex(of: "--mcp-config"), launch.arguments[index + 1].hasPrefix("/") {
            let path = launch.arguments[index + 1], manager = FileManager.default
            func mode(_ path: String) -> Int { (try? manager.attributesOfItem(atPath: path)[.posixPermissions] as? Int) ?? -1 }
            config = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "", mode(path), mode((path as NSString).deletingLastPathComponent))
        }
        launches.update { $0.append(Launch(executable: launch.executable, arguments: launch.arguments, environment: launch.environment,
                                           directory: launch.directory, input: String(decoding: launch.input, as: UTF8.self),
                                           directoryWasEmpty: empty, config: config)) }
        for line in lines where !onLine(line) { stoppedByConsumer.update { $0 = true }; return AssistantProcessResult(status: 143, standardError: "") }
        if hang {
            do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { cancelled.update { $0 = true }; throw error }
        }
        return AssistantProcessResult(status: status, standardError: standardError)
    }
}

/// A home with an executable `claude` stub in ~/.local/bin and a token file.
func makeHome(_ root: URL, _ name: String, tokenMode: Int? = 0o600, cli: Bool = true) throws -> URL {
    let home = root.appendingPathComponent(name, isDirectory: true)
    try? FileManager.default.removeItem(at: home)
    try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/bin"), withIntermediateDirectories: true)
    if cli {
        let binary = home.appendingPathComponent(".local/bin/claude")
        try "#!/bin/sh\nexit 1\n".write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
    }
    if let tokenMode {
        let token = home.appendingPathComponent(ClaudeRunner.tokenPath)
        try FileManager.default.createDirectory(at: token.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "sk-ant-oat01-FAKE-TEST-TOKEN\n".write(to: token, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: tokenMode], ofItemAtPath: token.path)
    }
    return home
}

func runner(_ home: URL, _ process: AssistantProcess, temporary: URL, timeout: TimeInterval = 5,
            tools: AssistantToolAccess? = nil) -> ClaudeRunner {
    ClaudeRunner(process: process, home: home, binaries: [home.appendingPathComponent(".local/bin/claude")],
                 temporaryDirectory: temporary, timeout: timeout, tools: { tools })
}

func context(_ flow: AssistantFlow = .organizeTomorrow) -> AssistantContext {
    var input = AssistantInput(now: ISO8601DateFormatter().date(from: "2026-11-08T12:40:00+01:00")!, timeZone: TimeZone(identifier: "Europe/Madrid")!)
    input.tasks = [AssistantTask(id: "t1", title: "Práctica 4", project: "Universidad", source: "Notion", day: "2026-11-09", estimateMinutes: 60, notes: "NOTA-SECRETA")]
    return AssistantContext(flow: flow, input: input)
}

func json(_ value: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: value), as: UTF8.self) }
func delta(_ text: String) -> String {
    json(["type": "stream_event", "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": text]]])
}
func result(_ text: String, error: Bool = false) -> String {
    json(["type": "result", "subtype": error ? "error_during_execution" : "success", "is_error": error, "result": text])
}
let initLine = json(["type": "system", "subtype": "init", "tools": [], "mcp_servers": []])

func throwsUnavailable(_ work: () async throws -> Void) async -> AssistantUnavailable? {
    do { try await work(); return nil } catch let error as AssistantUnavailable { return error } catch { return nil }
}
