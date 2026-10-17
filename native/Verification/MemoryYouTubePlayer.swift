import Foundation

/// In-memory adapter: policy tests cross the same verbs as the WebKit host.
@MainActor
final class MemoryYouTubePlayer: YouTubePlayback {
    let connectionTimeout: TimeInterval = 18
    var snapshot = YouTubePlayerSnapshot()
    var commands: [String] = []
    var autoCompleteSelection = true
    var deferPoll = false
    var pendingPoll: (@MainActor @Sendable (YouTubePlayerSnapshot?, Error?) -> Void)?

    init() {
        snapshot.ready = true
        snapshot.playlist = ["a", "b", "c"]
        snapshot.playerState = 2
        snapshot.volume = 20
        snapshot.currentTime = 0
        snapshot.duration = 100
        snapshot.videoID = "a"
        snapshot.playlistIndex = 0
        snapshot.trackName = "Track"
    }

    func load(_ playlistID: String) { commands.append("load:\(playlistID)") }
    func play(volume: Double, completion: @escaping YouTubeCommandReply) {
        commands.append("play")
        snapshot.volume = volume
        snapshot.playerState = 1
        completion()
    }
    func playAt(_ index: Int, volume: Double, playing: Bool, completion: @escaping YouTubeCommandReply) {
        commands.append("playAt:\(index)")
        snapshot.volume = volume
        snapshot.currentTime = 0
        if autoCompleteSelection {
            snapshot.playlistIndex = index
            snapshot.videoID = snapshot.playlist[index]
            snapshot.playerState = playing ? 1 : 2
        } else {
            snapshot.playlistIndex = -1
            snapshot.videoID = ""
            snapshot.playerState = 3
        }
        completion()
    }
    func seek(_ second: Double, playing: Bool, completion: @escaping YouTubeCommandReply) {
        commands.append("seek:\(second)")
        snapshot.currentTime = second
        snapshot.playerState = playing ? 1 : 2
        completion()
    }
    func pause(completion: @escaping YouTubeCommandReply) {
        commands.append("pause")
        snapshot.playerState = 2
        completion()
    }
    func setVolume(_ volume: Double, completion: @escaping YouTubeCommandReply) {
        commands.append("volume:\(volume)")
        snapshot.volume = volume
        completion()
    }
    func poll(completion: @escaping @MainActor @Sendable (YouTubePlayerSnapshot?, Error?) -> Void) {
        if deferPoll { pendingPoll = completion; return }
        let value = snapshot
        snapshot.ended = false
        snapshot.playerError = 0
        completion(value, nil)
    }
    func stop() { commands.append("stop") }
}
