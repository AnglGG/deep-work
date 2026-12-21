import Foundation

final class StateStore {
    let url: URL

    init(directory: URL) {
        url = directory.appendingPathComponent("state.json")
    }

    var settings: [String: Any]? {
        guard let data = try? Data(contentsOf: url),
            let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return saved["settings"] as? [String: Any]
    }

    func loadJSON() throws -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            _ = try JSONSerialization.jsonObject(with: data)
            return String(decoding: data, as: UTF8.self)
        } catch {
            // Keep the damaged original and a backup rather than discard history silently.
            let backup = url.deletingLastPathComponent().appendingPathComponent(
                "state-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            throw error
        }
    }

    func write(_ text: String) throws {
        guard let data = text.data(using: .utf8), data.count < 20_000_000,
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            // Same rule as StateSchema (supported = 1): a newer document is written only when it declares
            // that schema 1 can still read it; a bare higher version is refused as before.
            let version = object["version"] as? Int, version >= 1, (object["readableBy"] as? Int ?? version) == 1,
            object["sessions"] is [Any]
        else {
            throw NSError(domain: "DeepWork", code: 1)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
