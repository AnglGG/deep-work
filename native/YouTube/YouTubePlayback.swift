import Foundation

/// Domain verbs hide IFrame commands and decoding from playback policy.
@MainActor
protocol YouTubePlayback: AnyObject {
    var connectionTimeout: TimeInterval { get }
    func load(_ playlistID: String)
    func play(volume: Double, completion: @escaping YouTubeCommandReply)
    func playAt(_ index: Int, volume: Double, playing: Bool, completion: @escaping YouTubeCommandReply)
    func seek(_ second: Double, playing: Bool, completion: @escaping YouTubeCommandReply)
    func pause(completion: @escaping YouTubeCommandReply)
    func setVolume(_ volume: Double, completion: @escaping YouTubeCommandReply)
    func poll(completion: @escaping @MainActor @Sendable (YouTubePlayerSnapshot?, Error?) -> Void)
    func stop()
}

typealias YouTubeCommandReply = @MainActor @Sendable () -> Void

struct YouTubePlayerSnapshot {
    var playlistTitle = ""
    var ready = false
    var playlist: [String] = []
    var playerState: Int?
    var currentTime: Double?
    var duration: Double?
    var playlistIndex: Int?
    var volume: Double?
    var muted: Bool?
    var trackName: String?
    var videoID: String?
    var playerError = 0
    var ended = false
    var visibility: String?

    init() {}
    init(_ info: [String: Any]) {
        playlistTitle = info["playlistTitle"] as? String ?? ""
        ready = info["ready"] as? Bool ?? false
        playlist = info["playlist"] as? [String] ?? []
        playerState = info["playerState"] as? Int
        currentTime = (info["currentTime"] as? NSNumber)?.doubleValue
        duration = info["duration"] as? Double
        playlistIndex = info["playlistIndex"] as? Int
        volume = info["volume"] as? Double
        muted = info["muted"] as? Bool
        trackName = info["trackName"] as? String
        videoID = info["videoID"] as? String
        playerError = info["playerError"] as? Int ?? 0
        ended = info["ended"] as? Bool ?? false
        visibility = info["visibility"] as? String
    }
}
