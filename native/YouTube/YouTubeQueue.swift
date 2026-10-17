import Foundation

/// Owns the consumed prefix, remaining suffix, history and restoration invariants.
struct YouTubeQueue {
    // The consumed prefix plus remaining suffix form one permutation, persisted by ID.
    private(set) var shuffleEnabled = true

    mutating func setShuffle(_ enabled: Bool) {
        guard enabled != shuffleEnabled else { return }
        shuffleEnabled = enabled
        if enabled {
            bag = playlist.filter { $0 != currentID }.shuffled()
            cursor = 0
        }
    }

    private(set) var playlist: [String] = []
    private(set) var bag: [String] = []
    private(set) var cursor = 0
    private(set) var currentID = ""
    private(set) var lastPlayedID = ""
    private(set) var sessionID = ""
    private(set) var history: [String] = []
    private(set) var needsNext = false

    mutating func resetPlaylist() {
        playlist = []
        bag = []
        cursor = 0
        currentID = ""
        lastPlayedID = ""
        history = []
        sessionID = ""
    }

    mutating func beginSession(_ id: String) {
        if id != sessionID {
            sessionID = id
            history = []
            needsNext = true
        } else if currentID.isEmpty {
            needsNext = true
        }
    }

    mutating func select(_ id: String) { currentID = id }

    mutating func didPlay() {
        lastPlayedID = currentID
        if history.last != currentID { history.append(currentID) }
    }

    mutating func previousID() -> String {
        if !shuffleEnabled, !playlist.isEmpty {
            let position = playlist.firstIndex(of: currentID) ?? 0
            return playlist[(position + playlist.count - 1) % playlist.count]
        }
        if history.last == currentID && history.count > 1 { history.removeLast() }
        return history.last ?? currentID
    }

    mutating func restore(_ saved: YouTubeShuffle) {
        bag = saved.bag
        // Ignore malformed persisted permutations rather than repeat IDs.
        if Set(bag).count != bag.count { bag = [] }
        cursor = min(bag.count, max(0, saved.cursor))
        currentID = saved.currentID
        lastPlayedID = saved.lastPlayedID
        sessionID = saved.sessionID
        history = saved.history
        needsNext = saved.needsNext
    }

    mutating func reconcile(_ ids: [String]) {
        let unique = ids.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        playlist = unique
        let existing = Set(unique)
        let consumed = bag.prefix(cursor).filter { existing.contains($0) }
        let remaining = bag.dropFirst(cursor).filter { existing.contains($0) }
        let added = unique.filter { !bag.contains($0) }.shuffled()
        bag = consumed + remaining + added
        cursor = consumed.count
        history = history.filter { existing.contains($0) }
    }
    mutating func next() -> String? {
        guard !playlist.isEmpty else { return nil }
        if !shuffleEnabled {
            let position = playlist.firstIndex(of: currentID) ?? -1
            needsNext = false
            return playlist[(position + 1) % playlist.count]
        }
        if cursor >= bag.count {
            bag = playlist.shuffled()
            cursor = 0
        }
        // Includes previews and returning through history at the end of a cycle.
        if bag.count - cursor > 1 && bag[cursor] == lastPlayedID,
            let other = (cursor + 1..<bag.count).first(where: { bag[$0] != lastPlayedID })
        {
            bag.swapAt(cursor, other)
        }
        // History can revisit the sole remaining ID from an earlier cycle.
        // It has then already sounded: consume it before refilling, never repeat it.
        if playlist.count > 1 && cursor == bag.count - 1 && bag[cursor] == lastPlayedID {
            cursor += 1
            return next()
        }
        let id = bag[cursor]
        cursor += 1
        needsNext = false
        return id
    }
}
