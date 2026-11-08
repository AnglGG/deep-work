import Foundation

/// Why iPhone usage cannot be shown; the UI says «iPhone no disponible».
public enum ActivityUnavailable: Error, Equatable, Sendable {
    /// Biome is protected: Deep Work lacks Full Disk Access (EPERM/EACCES).
    case noPermission
    /// No iPhone App.InFocus stream on this Mac (Screen Time sharing off or no device).
    case noDevice
    /// The undocumented SEGB/protobuf layout did not parse (it may change with macOS).
    case unrecognizedFormat
}

/// Reads iPhone app usage that Screen Time sharing syncs into Biome
/// (`streams/restricted/App.InFocus/remote/<device>/`).
///
/// Read-only: segment files are opened for reading and `sync.db` is queried from a temporary
/// copy, so nothing under Biome is ever written. Incremental: each file's size, modification
/// date and processed record count are remembered, and only new records are parsed; open
/// starts are paired with their end across files and reads.
public final class IPhoneUsageReader {
    private struct Cursor: Equatable { var size: Int; var modified: Date; var records: Int }

    private let biome: URL
    private let fileManager = FileManager.default
    private var device: String?
    private var cursors: [String: Cursor] = [:]
    private var pending: [String: Date] = [:]
    private var intervals: [UsageInterval] = []
    private var seen: Set<String> = []

    public init(biomeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Biome")) {
        biome = biomeDirectory
    }

    /// Completed iPhone intervals that end after `since`, sorted by start.
    public func read(since: Date) -> Result<[UsageInterval], ActivityUnavailable> {
        let remote = biome.appendingPathComponent("streams/restricted/App.InFocus/remote")
        let directory: URL, names: [String]
        do {
            let devices = try visible(remote)
            guard let device = resolveDevice(devices, in: remote) else { return .failure(.noDevice) }
            directory = remote.appendingPathComponent(device)
            names = try visible(directory)
        } catch {
            return .failure(Self.unavailable(error))
        }
        var events: [InFocusEvent] = [], newRecords = 0, recognized = false
        for name in names.sorted(by: Self.segmentOrder) {
            let url = directory.appendingPathComponent(name)
            guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            let modified = attributes[.modificationDate] as? Date ?? .distantPast
            if let cursor = cursors[name], cursor.size == size, cursor.modified == modified {
                recognized = true
                continue
            }
            let data: Data
            do { data = try Data(contentsOf: url, options: .mappedIfSafe) } catch {
                if Self.unavailable(error) == .noPermission { return .failure(.noPermission) }
                continue
            }
            guard let records = SEGB.records([UInt8](data)) else { continue }
            recognized = true
            let processed = cursors[name].map { $0.size <= size ? $0.records : 0 } ?? 0
            let fresh = records.dropFirst(min(processed, records.count))
            newRecords += fresh.count
            events += fresh.compactMap(InFocusEvent.parse)
            cursors[name] = Cursor(size: size, modified: modified, records: records.count)
        }
        cursors = cursors.filter { names.contains($0.key) }
        if !names.isEmpty && intervals.isEmpty && pending.isEmpty && (!recognized || newRecords > 0 && events.isEmpty) {
            return .failure(.unrecognizedFormat)
        }
        pair(events)
        return .success(intervals.filter { $0.end > since }.sorted { $0.start < $1.start })
    }

    private func pair(_ events: [InFocusEvent]) {
        let ordered = events.sorted { $0.time != $1.time ? $0.time < $1.time : !$0.starting && $1.starting }
        for event in ordered {
            if event.starting {
                pending[event.bundleID] = event.time
                continue
            }
            guard let start = pending.removeValue(forKey: event.bundleID) else { continue }
            let duration = event.time.timeIntervalSince(start)
            let key = event.bundleID + "|" + String(start.timeIntervalSinceReferenceDate)
            guard duration > 0, duration <= 12 * 3600, seen.insert(key).inserted else { continue }
            intervals.append(UsageInterval(device: .iphone, bundleID: event.bundleID, start: start, end: event.time))
        }
    }

    /// The iOS peer from `sync.db` (DevicePeer, platform 2) when it has a stream; else the most
    /// recently updated remote device.
    private func resolveDevice(_ devices: [String], in remote: URL) -> String? {
        if let device, devices.contains(device) { return device }
        let peers = Self.iOSPeers(biome.appendingPathComponent("sync/sync.db"))
        device = devices.first { name in peers.contains(name.lowercased()) }
            ?? devices.max { modified(remote.appendingPathComponent($0)) < modified(remote.appendingPathComponent($1)) }
        return device
    }

    private func modified(_ url: URL) -> Date {
        (try? fileManager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
    }

    private func visible(_ directory: URL) throws -> [String] {
        try fileManager.contentsOfDirectory(atPath: directory.path).filter { !$0.hasPrefix(".") }
    }

    /// All string values of iOS rows in DevicePeer, lowercased; queried on a temporary copy.
    private static func iOSPeers(_ database: URL) -> Set<String> {
        let manager = FileManager.default
        guard manager.isReadableFile(atPath: database.path) else { return [] }
        let copy = manager.temporaryDirectory.appendingPathComponent("deep-work-biome-" + UUID().uuidString)
        defer { try? manager.removeItem(at: copy) }
        do {
            try manager.createDirectory(at: copy, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] where manager.fileExists(atPath: database.path + suffix) {
                let target = copy.appendingPathComponent("sync.db" + suffix).path
                try manager.copyItem(atPath: database.path + suffix, toPath: target)
            }
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            process.arguments = ["-readonly", "-json", copy.appendingPathComponent("sync.db").path,
                                 "SELECT * FROM DevicePeer WHERE platform = 2;"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return Set(rows.flatMap { $0.values.compactMap { ($0 as? String)?.lowercased() } })
        } catch {
            return []
        }
    }

    private static func segmentOrder(_ left: String, _ right: String) -> Bool {
        if let leftNumber = Int(left), let rightNumber = Int(right) { return leftNumber < rightNumber }
        return left < right
    }

    static func unavailable(_ error: Error) -> ActivityUnavailable {
        let error = error as NSError
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        let posix: Int? = error.domain == NSPOSIXErrorDomain ? error.code
            : underlying?.domain == NSPOSIXErrorDomain ? underlying?.code : nil
        let denied = error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError
        if denied || posix == Int(EPERM) || posix == Int(EACCES) {
            return .noPermission
        }
        if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError || posix == Int(ENOENT) {
            return .noDevice
        }
        return .unrecognizedFormat
    }
}
