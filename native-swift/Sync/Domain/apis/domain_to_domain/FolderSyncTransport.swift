import Foundation

/// Both ends through a folder of this machine: one file per order and one for the photo. For two processes of the same Mac
/// (Claude's local server and Deep Work); not a way to sync devices.
@MainActor public final class FolderSyncTransport: SyncTransport {
    private let orders: URL, photoFile: SyncFile
    nonisolated(unsafe) private var watcher: DispatchSourceFileSystemObject?
    public init(_ folder: URL) throws {
        orders = folder.appendingPathComponent("orders", isDirectory: true); photoFile = SyncFile(folder.appendingPathComponent("photo.json"))
        try FileManager.default.createDirectory(at: orders, withIntermediateDirectories: true)
    }
    deinit { watcher?.cancel() }
    /// Mac: `changed` runs on the main queue when an order arrives or leaves.
    public func watch(_ changed: @escaping @Sendable () -> Void) {
        let descriptor = open(orders.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler(handler: changed); source.setCancelHandler { close(descriptor) }
        watcher?.cancel(); watcher = source; source.resume()
    }
    private func file(_ id: String) -> URL { orders.appendingPathComponent(Data(id.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_") + ".json") }
    public func send(_ parcels: [SyncParcel]) async throws {
        for parcel in parcels where !FileManager.default.fileExists(atPath: file(parcel.id).path) { try SyncFile(file(parcel.id)).save(parcel.data) }
    }
    public func remove(_ ids: [String]) async throws {
        for id in ids { do { try FileManager.default.removeItem(at: file(id)) } catch let error as CocoaError where error.code == .fileNoSuchFile {} }
    }
    public func photo() async throws -> Data? { try photoFile.load() }
    public func publish(_ photo: Data) async throws { try photoFile.save(photo) }
    public func orders(since token: Data?) async throws -> SyncOrderBatch {
        let names = try FileManager.default.contentsOfDirectory(atPath: orders.path).filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted()
        let parcels = names.compactMap { name -> SyncParcel? in
            guard let id = Data(base64Encoded: String(name.dropLast(5)).replacingOccurrences(of: "_", with: "/")).map({ String(decoding: $0, as: UTF8.self) }),
                  let data = try? Data(contentsOf: orders.appendingPathComponent(name)) else { return nil }
            return SyncParcel(id: id, data: data)
        }
        return SyncOrderBatch(parcels: parcels, complete: true)
    }
}
