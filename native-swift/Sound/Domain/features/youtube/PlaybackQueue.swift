import Foundation

struct PlaybackQueue: Codable, Equatable {
    var playlistID = ""
    var bag: [String] = []
    var cursor = 0
    var currentID = ""
    var lastPlayedID = ""
    var sessionID = ""
    var history: [String] = []
    var needsNext = false
    var ids: [String] = []
    enum CodingKeys: String, CodingKey {
        case playlistID, bag, cursor, currentID, lastPlayedID, sessionID, history, needsNext
    }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        playlistID = try values.decodeIfPresent(String.self, forKey: .playlistID) ?? ""
        bag = try values.decodeIfPresent([String].self, forKey: .bag) ?? []
        cursor = try values.decodeIfPresent(Int.self, forKey: .cursor) ?? 0
        currentID = try values.decodeIfPresent(String.self, forKey: .currentID) ?? ""
        lastPlayedID = try values.decodeIfPresent(String.self, forKey: .lastPlayedID) ?? ""
        sessionID = try values.decodeIfPresent(String.self, forKey: .sessionID) ?? ""
        history = try values.decodeIfPresent([String].self, forKey: .history) ?? []
        needsNext = try values.decodeIfPresent(Bool.self, forKey: .needsNext) ?? false
    }
    static func uniqueIDs(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }
    mutating func reconcile(_ list: [String], permute: ([String]) -> [String]) {
        ids = Self.uniqueIDs(list)
        let availableIDs = Set(ids)
        if Set(bag).count != bag.count { bag = []; cursor = 0 }
        cursor = min(bag.count, max(0, cursor))
        let queuedIDs = Set(bag)
        let consumed = bag.prefix(cursor).filter { availableIDs.contains($0) }
        let remaining = bag.dropFirst(cursor).filter { availableIDs.contains($0) }
        bag = consumed + remaining + permute(ids.filter { !queuedIDs.contains($0) })
        cursor = consumed.count
        history = history.filter { availableIDs.contains($0) }
    }
    mutating func next(shuffle: Bool, permute: ([String]) -> [String]) -> String? {
        guard !ids.isEmpty else { return nil }
        if !shuffle {
            needsNext = false
            return ids[((ids.firstIndex(of: currentID) ?? -1) + 1) % ids.count]
        }
        if cursor >= bag.count { bag = permute(ids); cursor = 0 }
        if bag.count - cursor > 1, bag[cursor] == lastPlayedID,
           let other = (cursor + 1..<bag.count).first(where: { bag[$0] != lastPlayedID }) {
            bag.swapAt(cursor, other)
        }
        if ids.count > 1, cursor == bag.count - 1, bag[cursor] == lastPlayedID {
            cursor += 1
            return next(shuffle: shuffle, permute: permute)
        }
        defer { cursor += 1; needsNext = false }
        return bag[cursor]
    }
    mutating func previous(shuffle: Bool) -> String? {
        guard !ids.isEmpty else { return nil }
        if !shuffle { return ids[((ids.firstIndex(of: currentID) ?? 0) + ids.count - 1) % ids.count] }
        if history.last == currentID, history.count > 1 { history.removeLast() }
        return history.last ?? currentID
    }
    mutating func played(_ id: String) {
        currentID = id; lastPlayedID = id
        if history.last != id { history.append(id) }
    }
}
