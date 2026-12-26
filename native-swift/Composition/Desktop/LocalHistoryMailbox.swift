import Foundation
import NativeApp
import AppShell
import Contracts

/// Same-user local control channel. All domain calls run on the main executor.
@MainActor public final class LocalHistoryMailbox {
    struct Request: Decodable {
        let token: String, operation: String
        let id: String?
        let version: String?, objective: String?, kind: String?, note: String?
        let start: String?, end: String?
        // Focus control (T3): a new session's length and task, and the range of a session listing.
        var minutes: Int? = nil, task: String? = nil, tasks: [String]? = nil, from: String? = nil, to: String? = nil
        /// `assistant_*` (integrations/mcp).
        var assistant: AssistantRequest? = nil
    }
    struct Response: Encodable {
        let ok: Bool; let error: String?; let record: HistoryBridge.Snapshot?; var notch: NotchDiagnostics? = nil
        var focus: FocusStatus? = nil, sessions: [FocusSession]? = nil, tasks: [FocusTask]? = nil, warning: String? = nil
        var sync: FocusSync? = nil, assistant: StoredValue? = nil
    }
    let directory: URL, bridge: HistoryBridge, runtime: NativeRuntime, token = UUID().uuidString + UUID().uuidString
    public var notchDiagnostics: () -> NotchDiagnostics? = { nil }
    /// Starts focus as the organizer does (a block from now) and names tasks; nil: plain sessions without tasks.
    weak var focusOrganizer: (any FocusControlOrganizer)?
    var onDiagnostic: (String, Int) -> Void = { operation, code in
        // Error descriptions can contain paths, tokens or user-entered text.
        NSLog("DeepWork.LocalHistoryMailbox %@ failed (code %ld)", operation, code)
    }
    private var watcher: DispatchSourceFileSystemObject?
    private var watchGeneration = 0
    var requestScanCount = 0
    private var lockFD: Int32 = -1
    public init(directory: URL, runtime: NativeRuntime) { self.directory = directory; self.runtime = runtime; bridge = HistoryBridge(runtime: runtime) }
    public func start() throws {
        guard lockFD < 0 else { return }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attrs = try manager.attributesOfItem(atPath: directory.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              attrs[.ownerAccountName] as? String == NSUserName(),
              (attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700 else {
            throw NSError(domain: "DeepWork.LocalHistoryMailbox.permissions", code: 1)
        }
        let fd = open(directory.appendingPathComponent("owner.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        var statInfo = stat()
        guard fd >= 0 else { throw NSError(domain: "DeepWork.LocalHistoryMailbox.lock", code: 1) }
        guard fstat(fd, &statInfo) == 0, (statInfo.st_mode & S_IFMT) == S_IFREG,
              statInfo.st_uid == getuid(), flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd); throw NSError(domain: "DeepWork.LocalHistoryMailbox.lock", code: 2)
        }
        lockFD = fd
        do {
            try watchDirectory()
            try publishEndpoint()
        } catch { stop(); throw error }
        // Watch before scanning so requests arriving during startup cannot be lost.
        process()
    }
    private func watchDirectory() throws {
        let descriptor = open(directory.path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw NSError(domain: "DeepWork.LocalHistoryMailbox.watch", code: Int(errno)) }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
            eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        watchGeneration += 1
        let generation = watchGeneration
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.watchGeneration == generation, let watcher = self.watcher else { return }
                // A queued write can arrive before the rename event. Never follow a replacement path.
                var observed = stat(), current = stat()
                let sameDirectory = fstat(descriptor, &observed) == 0 && lstat(self.directory.path, &current) == 0
                    && observed.st_dev == current.st_dev && observed.st_ino == current.st_ino
                if !sameDirectory || !watcher.data.intersection([.delete, .rename, .revoke]).isEmpty {
                    self.onDiagnostic("watch_directory", Int(ESTALE))
                    self.stop()
                    return
                }
                self.process()
            }
        }
        source.setCancelHandler { close(descriptor) }
        watcher = source
        source.resume()
    }
    private func publishEndpoint() throws {
        let manager = FileManager.default
        let data = try JSONSerialization.data(withJSONObject: ["token": token, "pid": ProcessInfo.processInfo.processIdentifier])
        let endpoint = directory.appendingPathComponent("endpoint.json")
        try data.write(to: endpoint, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: endpoint.path)
    }
    public func stop() {
        watchGeneration += 1
        watcher?.cancel(); watcher = nil
        let endpoint = directory.appendingPathComponent("endpoint.json")
        if let data = try? Data(contentsOf: endpoint),
           let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any], value["token"] as? String == token {
            try? FileManager.default.removeItem(at: endpoint)
        }
        if lockFD >= 0 { flock(lockFD, LOCK_UN); close(lockFD); lockFD = -1 }
    }
    deinit {
        watcher?.cancel()
        if lockFD >= 0 { flock(lockFD, LOCK_UN); close(lockFD) }
    }
}
