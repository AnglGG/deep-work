import Foundation
import NativeApp
import AppShell

/// Same-user local control channel. All domain calls run on the main executor.
@MainActor public final class LocalHistoryMailbox {
    struct Request: Decodable {
        let token: String, operation: String
        let id: String?
        let version: String?, objective: String?, kind: String?, note: String?
    }
    struct Response: Encodable { let ok: Bool; let error: String?; let record: HistoryBridge.Snapshot?; var notch: NotchDiagnostics? = nil }
    let directory: URL, bridge: HistoryBridge, token = UUID().uuidString + UUID().uuidString
    public var notchDiagnostics: () -> NotchDiagnostics? = { nil }
    private var timer: Timer?
    private var lockFD: Int32 = -1
    public init(directory: URL, runtime: NativeRuntime) { self.directory = directory; bridge = HistoryBridge(runtime: runtime) }
    public func start() throws {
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
        do { try publishEndpoint() } catch { stop(); throw error }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.process() }
        }
    }
    private func publishEndpoint() throws {
        let manager = FileManager.default
        let data = try JSONSerialization.data(withJSONObject: ["token": token, "pid": ProcessInfo.processInfo.processIdentifier])
        let endpoint = directory.appendingPathComponent("endpoint.json")
        try data.write(to: endpoint, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: endpoint.path)
    }
    public func stop() {
        timer?.invalidate(); timer = nil
        let endpoint = directory.appendingPathComponent("endpoint.json")
        if let data = try? Data(contentsOf: endpoint),
           let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any], value["token"] as? String == token {
            try? FileManager.default.removeItem(at: endpoint)
        }
        if lockFD >= 0 { flock(lockFD, LOCK_UN); close(lockFD); lockFD = -1 }
    }
    public func process() {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        let requests = files.filter { name in
            name.hasSuffix(".request") && UUID(uuidString: String(name.dropLast(".request".count))) != nil
        }
        for name in requests.sorted().prefix(64) {
            let id = String(name.dropLast(".request".count))
            guard UUID(uuidString: id) != nil else { continue }
            processRequest(name: name, id: id)
        }
    }
}
