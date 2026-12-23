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

    /// Only a whole document of this version reaches the disk. The object is checked before it becomes text: reading the
    /// text back to check it doubled the time of every pause, start and finish.
    func write(_ object: [String: Any]) throws {
        // As `StateSchema`: a newer document is written only when it declares that schema 1 can still read it.
        guard let version = object["version"] as? Int, version >= 1, (object["readableBy"] as? Int ?? version) == 1, object["sessions"] is [Any], let data = try text.data(object), data.count < 20_000_000 else {
            throw NSError(domain: "DeepWork", code: 1)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
    private let text = EnvelopeText()
}

/// The document as JSON. A gesture saves it several times and the whole history is in it: the text of each session, each setting
/// and each entry of a setting (a planned block) that is the same object as in the last save is used again, so a save costs what
/// changed. Nothing is compared: writing an equal copy again costs less than finding out that it is equal.
final class EnvelopeText {
    private var kept: [String: (object: Any, text: Data)] = [:], next: [String: (object: Any, text: Data)] = [:]
    /// nil when something in it has no JSON.
    func data(_ envelope: [String: Any]) throws -> Data? {
        var result = Data()
        next = [:]
        defer { kept = next; next = [:] }
        guard try object(envelope, into: &result, { key, value, result in
            if key == "sessions", let sessions = value as? [[String: Any]] {
                result.append(UInt8(ascii: "["))
                for (index, session) in sessions.enumerated() {
                    if index > 0 { result.append(UInt8(ascii: ",")) }
                    guard try self.part(session, named: (session["id"] as? String).map { "sessions/" + $0 }, into: &result) else { return false }
                }
                result.append(UInt8(ascii: "]")); return true
            }
            if key == "settings", let settings = value as? [String: Any] {
                return try self.object(settings, into: &result) { key, value, result in
                    let name = "settings/" + key
                    // Entries written by the app, not yet the ones read from disk: those are one object until they change.
                    guard type(of: value) == [String: Any].self else { return try self.part(value, named: name, into: &result) }
                    return try self.object(value as! [String: Any], into: &result) { try self.part($1, named: name + "/" + $0, into: &$2) }
                }
            }
            return try self.part(value, named: nil, into: &result)
        }) else { return nil }
        return result
    }
    private func object(_ members: [String: Any], into result: inout Data, _ write: (String, Any, inout Data) throws -> Bool) throws -> Bool {
        result.append(UInt8(ascii: "{"))
        for (index, key) in members.keys.sorted().enumerated() {
            if index > 0 { result.append(UInt8(ascii: ",")) }
            guard try part(key, named: nil, into: &result) else { return false }
            result.append(UInt8(ascii: ":"))
            guard try write(key, members[key]!, &result) else { return false }
        }
        result.append(UInt8(ascii: "}"))
        return true
    }
    private func part(_ value: Any, named name: String?, into result: inout Data) throws -> Bool {
        if let name, let known = kept[name], SessionJSON.untouched(known.object, value) { result.append(known.text); next[name] = known; return true }
        guard JSONSerialization.isValidJSONObject([value]) else { return false }
        let text = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        result.append(text)
        if let name { next[name] = (value, text) }
        return true
    }
}
