import Foundation

/// Where one end keeps what it must not lose.
public protocol SyncStore: AnyObject {
    /// nil: nothing saved yet.
    func load() throws -> Data?
    /// When it returns the data is on disk; when it throws the previous data still is.
    func save(_ data: Data) throws
}

/// A file replaced whole: written aside, flushed to the disk and renamed over the old one, so an app killed half-way
/// leaves the old or the new, never a mix. Left out of backups: a restored phone must start a new queue, not repeat an old one.
public final class SyncFile: SyncStore {
    public let url: URL
    public init(_ url: URL) { self.url = url }
    public func load() throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }
    public func save(_ data: Data) throws {
        let folder = url.deletingLastPathComponent(), manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var aside = folder.appendingPathComponent("." + url.lastPathComponent + ".new")
        try data.write(to: aside)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: aside.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? aside.setResourceValues(values)
        let handle = try FileHandle(forWritingTo: aside)
        defer { try? handle.close() }
        try handle.synchronize()
        guard rename(aside.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
