import Foundation
import Security

public enum MCPTokenError: Error, Equatable {
    case randomUnavailable(OSStatus)
    case io(Int32)
}

/// Deep Work's own MCP bearer token: 256 random bits, base64url, kept in `<directory>/mcp-token` (mode 600).
public struct MCPTokenStore: Sendable {
    public let file: URL

    public init(directory: URL) { file = directory.appendingPathComponent("mcp-token") }

    /// The stored token, or a fresh one when the file is missing, malformed, a symlink, not ours or readable by others.
    public func loadOrCreate() throws -> String {
        if let token = storedToken() { return token }
        return try rotate()
    }

    /// Replaces the stored token; the previous one stops working once the server receives the new one.
    @discardableResult
    public func rotate() throws -> String {
        let token = try Self.generate()
        try write(token)
        return token
    }

    /// A fresh token kept only in memory (the assistant's private server); never written to disk.
    public static func ephemeral() throws -> String { try generate() }

    static func generate() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw MCPTokenError.randomUnavailable(status) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func isWellFormed(_ token: String) -> Bool {
        token.utf8.count == 43 && token.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 95 }
    }

    private func storedToken() -> String? {
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_mode & 0o777 == 0o600, let data = FileManager.default.contents(atPath: file.path) else { return nil }
        let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.isWellFormed(token) ? token : nil
    }

    private func write(_ token: String) throws {
        let directory = file.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let temporary = directory.appendingPathComponent(".mcp-token-" + UUID().uuidString)
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw MCPTokenError.io(errno) }
        let bytes = Array((token + "\n").utf8)
        let written = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        let failed = written != bytes.count || fchmod(descriptor, 0o600) != 0 || fsync(descriptor) != 0
        let code = errno
        close(descriptor)
        guard !failed, rename(temporary.path, file.path) == 0 else {
            let error = failed ? code : errno
            unlink(temporary.path)
            throw MCPTokenError.io(error)
        }
    }
}

/// Text Deep Work shows in its settings so Ángel can register the server in Claude Code.
public enum MCPClientSetup {
    public static func url(port: UInt16) -> String { "http://127.0.0.1:\(port)/mcp" }

    public static func claudeCodeCommand(port: UInt16, token: String) -> String {
        "claude mcp add --transport http --scope user deep-work \(url(port: port)) --header "
            + shellQuoted("Authorization: Bearer " + token)
    }

    static func shellQuoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
