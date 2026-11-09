import Foundation

public struct AssistantLaunch: Sendable {
    public var executable: URL
    public var arguments: [String]
    public var environment: [String: String]
    public var directory: URL
    public var input: Data
}

public struct AssistantProcessResult: Equatable, Sendable {
    public var status: Int32
    public var standardError: String
    public init(status: Int32, standardError: String) { self.status = status; self.standardError = standardError }
}

/// Launches one child process, writes `input` to its stdin and streams stdout line by line.
/// `onLine` returns false to stop the child. Cancelling the calling task terminates the child: SIGTERM to its process
/// group first, then SIGKILL, and the result no longer waits for descendants that keep stdout or stderr open.
public protocol AssistantProcess: Sendable {
    func run(_ launch: AssistantLaunch,
             onLine: @escaping @Sendable (String) -> Bool) async throws -> AssistantProcessResult
}

public struct SystemAssistantProcess: AssistantProcess {
    typealias Continuation = CheckedContinuation<AssistantProcessResult, Error>
    public init() {}

    public func run(_ launch: AssistantLaunch,
                    onLine: @escaping @Sendable (String) -> Bool) async throws -> AssistantProcessResult {
        let control = Control()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: Continuation) in
                let process = Process(), output = Pipe(), errors = Pipe(), stdin = Pipe()
                process.executableURL = launch.executable
                process.arguments = launch.arguments
                process.environment = launch.environment
                process.currentDirectoryURL = launch.directory
                process.standardInput = stdin
                process.standardOutput = output
                process.standardError = errors
                let exited = DispatchGroup(), readers = DispatchGroup(), errorText = Locked("")
                let finish = Once { continuation.resume(returning: AssistantProcessResult(
                    status: process.terminationStatus, standardError: errorText.get())) }
                exited.enter(); readers.enter(); readers.enter()
                process.terminationHandler = { _ in exited.leave() }
                do { try process.run() } catch {
                    continuation.resume(throwing: error)
                    return
                }
                control.started(process) {
                    // Stopped: the child is gone or killed; descendants may still hold the pipes open.
                    exited.notify(queue: .global()) {
                        DispatchQueue.global().asyncAfter(deadline: .now() + Control.grace) { finish.run() }
                    }
                }
                DispatchQueue.global().async {
                    Self.readLines(output.fileHandleForReading, control: control, onLine: onLine)
                    readers.leave()
                }
                DispatchQueue.global().async {
                    let data = errors.fileHandleForReading.readDataToEndOfFile().prefix(4096)
                    errorText.set(String(bytes: data, encoding: .utf8) ?? "")
                    readers.leave()
                }
                DispatchQueue.global().async {
                    // A child that exits early must not raise SIGPIPE in the app.
                    _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                    try? stdin.fileHandleForWriting.write(contentsOf: launch.input)
                    try? stdin.fileHandleForWriting.close()
                }
                exited.notify(queue: .global()) { readers.notify(queue: .global()) { finish.run() } }
            }
        } onCancel: { control.stop() }
    }

    private static func readLines(_ handle: FileHandle, control: Control, onLine: (String) -> Bool) {
        var pending = Data(), stopped = false
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while !stopped, let newline = pending.firstIndex(of: 0x0A) {
                let line = String(bytes: pending[pending.startIndex..<newline], encoding: .utf8) ?? ""
                pending.removeSubrange(pending.startIndex...newline)
                if !onLine(line) {
                    stopped = true
                    control.stop()
                }
            }
        }
        if !stopped, !pending.isEmpty { _ = onLine(String(bytes: pending, encoding: .utf8) ?? "") }
    }
}

/// Terminates the child whether the stop arrives before or after it starts; a child that ignores SIGTERM gets
/// SIGKILL after `grace`; both go to its process group.
private final class Control: @unchecked Sendable {
    static let grace: TimeInterval = 0.5
    private let lock = NSLock()
    private var process: Process?, onStop: (() -> Void)?, stopped = false
    func started(_ value: Process, onStop: @escaping () -> Void) {
        lock.lock(); process = value; self.onStop = onStop; let stop = stopped; lock.unlock()
        if stop { halt(value, onStop) }
    }
    func stop() {
        lock.lock(); let first = !stopped; stopped = true; let value = process, onStop = onStop; lock.unlock()
        if first, let value, let onStop { halt(value, onStop) }
    }
    private func halt(_ value: Process, _ onStop: () -> Void) {
        Self.signal(value, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.grace) { Self.signal(value, SIGKILL) }
        onStop()
    }
    /// Signals the child's group (Foundation starts it as the leader of its own), or the child alone. Only while
    /// the child runs: once reaped its pid may belong to someone else.
    private static func signal(_ value: Process, _ number: Int32) {
        let pid = value.processIdentifier
        guard value.isRunning else { return }
        kill(getpgid(pid) == pid ? -pid : pid, number)
    }
}

/// Runs `body` once, however many times it is asked.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var body: (() -> Void)?
    init(_ body: @escaping () -> Void) { self.body = body }
    func run() { lock.lock(); let value = body; body = nil; lock.unlock(); value?() }
}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ newValue: Value) { lock.lock(); value = newValue; lock.unlock() }
}
