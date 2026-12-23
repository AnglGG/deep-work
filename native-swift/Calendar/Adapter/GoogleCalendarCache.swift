import Foundation

/// The last Google calendar list, sync tokens, raw recurring masters/overrides and event windows on disk,
/// so a launch paints them at once while the backend runs an incremental sync in the background
/// (stale-while-revalidate). One file per app (0600), tied to the connected account.
final class GoogleCalendarCache {
    struct Snapshot {
        struct Calendar: Codable { var option: CalendarOption, role: String }
        struct Window: Codable { var start: Date, end: Date, events: [CalendarEvent], checked: Date }
        var account: String
        var calendars: [Calendar]?
        var windows: [String: Window]
        var etags: [String: String]
        var reminders: [String: Int]
        /// Incremental sync state (v2): persisted so warm launches run a tiny delta instead of a 155-day refetch + N+1.
        var syncTokens: [String: String] = [:]
        var listSyncToken: String? = nil
        var rawByCalendar: [String: GoogleRawMap] = [:]
        var seriesRules: [String: [String]] = [:]
    }
    /// The file without its raw records, which stay as text (`GoogleRawMap`).
    private struct Head: Codable {
        var version = 2
        var account: String, calendars: [Snapshot.Calendar]?, windows: [String: Snapshot.Window], etags: [String: String], reminders: [String: Int]
        var syncTokens: [String: String], listSyncToken: String?, seriesRules: [String: [String]]
        /// nil: saved before the rooms were read.
        var rooms: Bool?
    }
    private static let raw = "rawByCalendar"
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

    /// The saved snapshot of `account` (nil: whose it is cannot be known now, so the one there is); anything else (another account, an older format, a damaged file) is deleted.
    func load(account: String?) -> Snapshot? {
        autoreleasepool {
            // Mapped: the records are read from the file itself. A save puts a new file in its place and this one stays whole
            // until nobody reads it.
            guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
            guard account?.isEmpty != true, let parts = JSONParts.members(data), let head = Self.head(data, parts), head.version == 2, account == nil || head.account == account else { clear(); return nil }
            var raw: [String: GoogleRawMap] = [:]
            if let place = parts.first(where: { $0.name == Self.raw })?.value {
                guard let calendars = JSONParts.members(data, at: place.lowerBound) else { clear(); return nil }
                for (id, records) in calendars {
                    guard let places = JSONParts.members(data, at: records.lowerBound) else { clear(); return nil }
                    raw[id] = GoogleRawMap(text: data, places: Dictionary(places.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 }))
                }
            }
            let digest = Fingerprint(data)
            queue.async { [self] in writtenHash = digest }
            return Snapshot(account: head.account, calendars: head.calendars, windows: head.windows, etags: head.etags, reminders: head.reminders,
                            // Shown as it is, and read whole once: a change at a time would never say which ones have a room.
                            syncTokens: head.rooms == true ? head.syncTokens : [:], listSyncToken: head.listSyncToken, rawByCalendar: raw, seriesRules: head.seriesRules)
        }
    }
    private static func head(_ data: Data, _ parts: [(name: String, value: Range<Int>)]) -> Head? {
        var text = Data("{".utf8)
        for part in parts where part.name != raw {
            if text.count > 1 { text.append(UInt8(ascii: ",")) }
            guard let name = try? JSONEncoder().encode(part.name) else { return nil }
            text.append(name); text.append(UInt8(ascii: ":")); text.append(data[part.value])
        }
        text.append(UInt8(ascii: "}"))
        return try? JSONDecoder().decode(Head.self, from: text)
    }
    private static func text(_ snapshot: Snapshot) throws -> Data {
        var text = try JSONEncoder().encode(Head(account: snapshot.account, calendars: snapshot.calendars, windows: snapshot.windows, etags: snapshot.etags,
            reminders: snapshot.reminders, syncTokens: snapshot.syncTokens, listSyncToken: snapshot.listSyncToken, seriesRules: snapshot.seriesRules, rooms: true))
        text.removeLast()
        text.append(Data(",\"\(raw)\":{".utf8))
        for (index, calendar) in snapshot.rawByCalendar.sorted(by: { $0.key < $1.key }).enumerated() {
            if index > 0 { text.append(UInt8(ascii: ",")) }
            text.append(try JSONEncoder().encode(calendar.key)); text.append(UInt8(ascii: ":"))
            try calendar.value.write(into: &text)
        }
        text.append(Data("}}".utf8))
        return text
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
            guard let data = try? Self.text(snapshot) else { return }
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
