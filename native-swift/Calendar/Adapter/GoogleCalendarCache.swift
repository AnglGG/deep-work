import Foundation

/// The last Google calendar list, sync tokens, raw recurring masters/overrides and event windows on disk,
/// so a launch paints them at once while the backend runs an incremental sync in the background
/// (stale-while-revalidate). One file per app (0600), tied to the connected account.
final class GoogleCalendarCache {
    struct Snapshot: Codable {
        struct Calendar: Codable { var option: CalendarOption, role: String }
        struct Window: Codable { var start: Date, end: Date, events: [CalendarEvent], checked: Date }
        var version = 2
        var account: String
        var calendars: [Calendar]?
        var windows: [String: Window]
        var etags: [String: String]
        var reminders: [String: Int]
        /// Incremental sync state (v2): persisted so warm launches run a tiny delta instead of a 155-day refetch + N+1.
        var syncTokens: [String: String] = [:]
        var listSyncToken: String? = nil
        var rawByCalendar: [String: [String: GoogleRawRecord]] = [:]
        var seriesRules: [String: [String]] = [:]
    }
    let file: URL
    private let queue = DispatchQueue(label: "deep-work.google-calendar-cache", qos: .utility)
    private var pending: DispatchWorkItem?
    /// Content fingerprint (count + 128-bit hash) after the last read/write (on `queue`): avoids keeping a multi-MB `Data` copy in RAM.
    private struct Fingerprint: Equatable {
        let count: Int, low: UInt64, high: UInt64
        init(_ data: Data) {
            count = data.count
            var h1: UInt64 = 14695981039346656037, h2: UInt64 = 1099511628211
            data.withUnsafeBytes { raw in
                for byte in raw {
                    h1 = (h1 ^ UInt64(byte)) &* 1099511628211
                    h2 = (h2 &* 6364136223846793005) &+ UInt64(byte) &+ 1442695040888963407
                }
            }
            low = h1; high = h2
        }
    }
    private var writtenHash: Fingerprint?

    init(directory: URL) { file = directory.appendingPathComponent("google-calendar-cache.json") }

    /// The saved snapshot of `account`; anything else (another account, an older format, a damaged file) is deleted.
    func load(account: String) -> Snapshot? {
        autoreleasepool {
            guard let data = try? Data(contentsOf: file) else { return nil }
            guard !account.isEmpty, let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
                  snapshot.version == 2, snapshot.account == account else { clear(); return nil }
            let digest = Fingerprint(data)
            queue.async { [self] in writtenHash = digest }
            return snapshot
        }
    }
    /// Writes `snapshot` half a second after the last change, off the main thread.
    func save(_ snapshot: @escaping () -> Snapshot?) {
        pending?.cancel()
        let next = DispatchWorkItem { [weak self] in
            guard let self, let value = snapshot() else { return }
            queue.async { self.write(value) }
        }
        pending = next
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: next)
    }
    func clear() {
        pending?.cancel(); pending = nil
        queue.async { [self] in writtenHash = nil; try? FileManager.default.removeItem(at: file) }
    }
    /// Waits for writes already queued (checks).
    func flush() { pending?.perform(); pending = nil; queue.sync {} }

    private func write(_ snapshot: Snapshot) {
        autoreleasepool {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            let digest = Fingerprint(data)
            guard digest != writtenHash else { return }
            let manager = FileManager.default
            try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Created 0600 under a temporary name, then renamed over the old file: never readable by others, never half written.
            let temporary = file.deletingLastPathComponent().appendingPathComponent("." + file.lastPathComponent + ".tmp")
            guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
            if rename(temporary.path, file.path) != 0 { try? manager.removeItem(at: temporary); return }
            writtenHash = digest
        }
        malloc_zone_pressure_relief(nil, 0)
    }
}
