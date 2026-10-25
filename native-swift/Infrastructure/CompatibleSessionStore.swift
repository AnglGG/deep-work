import Foundation

public final class CompatibleSessionStore: SessionStorage {
    let document: CompatibleDocument
    public convenience init(directory: URL) { self.init(document: .open(directory: directory)) }
    init(document: CompatibleDocument) { self.document = document }
    public func load() throws -> SessionsArchive {
        try document.read { envelope in
            let settings = envelope["settings"] as? [String: Any] ?? [:]
            let minutes = settings["minutes"] as? Int ?? 45
            let config = SessionConfiguration(minutes: (1...1440).contains(minutes) ? minutes : 45,
                mode: settings["mode"] as? String == "stopwatch" ? "stopwatch" : "timer",
                kind: settings["kind"] as? String == "shallow" ? "shallow" : "deep")
            let records = try (envelope["sessions"] as? [[String: Any]] ?? []).map(SessionJSON.decode)
            let active = try (envelope["active"] as? [String: Any]).map(SessionJSON.decode)
            return SessionsArchive(configuration: config, active: active, records: records)
        }
    }
    public func save(_ archive: SessionsArchive) throws {
        try document.transaction { next in
            let before = next
            try Self.write(archive, into: &next)
            try SessionEffectJournal.recordChanges(from: before, into: &next)
        }
    }
    static func write(_ archive: SessionsArchive, into next: inout [String: Any]) throws {
        var settings = next["settings"] as? [String: Any] ?? [:]
        settings["minutes"] = archive.configuration.minutes
        settings["kind"] = archive.configuration.kind
        settings["mode"] = archive.configuration.mode
        next["settings"] = settings
        let previous = (next["sessions"] as? [[String: Any]] ?? []) +
            ((next["active"] as? [String: Any]).map { [$0] } ?? [])
        func encode(_ record: SessionRecord) throws -> [String: Any] {
            try SessionJSON.encode(record, previous: previous.first { $0["id"] as? String == record.id } ?? [:])
        }
        next["sessions"] = try archive.records.map(encode)
        next["active"] = try archive.active.map(encode) ?? NSNull()
    }
}

public struct SystemSessionClock: SessionClock {
    public init() {}
    public var now: Double { Date().timeIntervalSince1970 * 1000 }
}
