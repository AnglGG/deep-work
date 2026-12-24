import Foundation

/// Where the agenda lives. The app, the widgets and Siri read and write through this.
public protocol AgendaStore: Sendable {
    func read() throws -> Agenda
    /// Reads, changes and writes as one step, also between processes. Nothing is written if `body` throws.
    @discardableResult func update(_ body: (inout Agenda) throws -> Void) throws -> Agenda
}

extension AgendaStore {
    /// The agenda as it is at `now`, for a screen. Without room to write it is still read: it only throws when it cannot be read.
    public func opened(now: Date, _ calendar: Calendar) throws -> Agenda {
        if let agenda = try? update({ $0.settle(now: now, calendar) }) { return agenda }
        var agenda = try read(); agenda.settle(now: now, calendar); return agenda
    }
}

public final class MemoryAgendaStore: AgendaStore, @unchecked Sendable {
    private let lock = NSLock()
    private var agenda: Agenda
    public init(_ agenda: Agenda = Agenda()) { self.agenda = agenda }
    public func read() -> Agenda { lock.withLock { agenda } }
    public func update(_ body: (inout Agenda) throws -> Void) rethrows -> Agenda {
        try lock.withLock { var copy = agenda; try body(&copy); agenda = copy; return copy }
    }
}

/// One JSON file, replaced atomically, with a lock shared by the app and its extensions.
public final class FileAgendaStore: AgendaStore, @unchecked Sendable {
    public let url: URL
    private let first: @Sendable () -> Agenda
    /// `first` is the agenda when there is no file yet.
    public init(url: URL, first: @escaping @Sendable () -> Agenda = { Agenda() }) { self.url = url; self.first = first }

    public func read() throws -> Agenda { try locked { try load() } }
    public func update(_ body: (inout Agenda) throws -> Void) throws -> Agenda {
        try locked {
            let exists = FileManager.default.fileExists(atPath: url.path), old = try load()
            var new = old
            try body(&new)
            if new != old || new.removed != old.removed || new.takenBack != old.takenBack || !exists {
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                try encoder.encode(new).write(to: url, options: .atomic)
            }
            return new
        }
    }
    private func load() throws -> Agenda {
        guard FileManager.default.fileExists(atPath: url.path) else { var new = first(); new.lost = true; new.alone = true; return new }
        let data = try Data(contentsOf: url)
        do {
            var agenda = try JSONDecoder().decode(Agenda.self, from: data)
            // Begun again by a version that did not say so.
            if agenda.lost == true, agenda.alone == nil { agenda.alone = true }
            return agenda
        } catch {
            // Unreadable: it is set aside, never overwritten.
            try FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("ilegible-\(Int(Date().timeIntervalSince1970)).json"))
            var new = Agenda(); new.lost = true; new.alone = true; return new
        }
    }
    private func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }
}
