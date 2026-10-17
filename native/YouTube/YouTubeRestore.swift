import Foundation

struct YouTubeShuffle: Codable {
    var playlistID: String
    var bag: [String]
    var cursor: Int
    var currentID: String
    var lastPlayedID: String
    var sessionID: String
    var history: [String]
    var needsNext: Bool

    init(_ saved: [String: Any]) {
        playlistID = saved[StateKey.playlistID.rawValue] as? String ?? ""
        bag = saved[StateKey.bag.rawValue] as? [String] ?? []
        cursor = saved[StateKey.cursor.rawValue] as? Int ?? 0
        currentID = saved[StateKey.currentID.rawValue] as? String ?? ""
        lastPlayedID = saved[StateKey.lastPlayedID.rawValue] as? String ?? ""
        sessionID = saved[StateKey.sessionID.rawValue] as? String ?? ""
        history = saved[StateKey.history.rawValue] as? [String] ?? []
        needsNext = saved[StateKey.needsNext.rawValue] as? Bool ?? false
    }
}

struct YouTubeRestore {
    let url: String
    let shuffleEnabled: Bool
    let index: Int
    let time: Double
    let shuffle: YouTubeShuffle?

    init(_ settings: [String: Any]) {
        url = settings[StateKey.youtubeURL.rawValue] as? String ?? YouTubeAudioController.defaultPlaylistURL
        shuffleEnabled = settings[StateKey.youtubeShuffleEnabled.rawValue] as? Bool ?? true
        index = max(0, settings[StateKey.youtubeIndex.rawValue] as? Int ?? 0)
        time = max(0, (settings[StateKey.youtubeTime.rawValue] as? NSNumber)?.doubleValue ?? 0)
        shuffle = (settings[StateKey.youtubeShuffle.rawValue] as? [String: Any]).map(YouTubeShuffle.init)
    }
}
