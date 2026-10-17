import Foundation

@main
struct NativePolicyVerification {
    @MainActor
    static func main() throws {
        var checks: [[String: Any]] = []
        func check(_ passed: Bool, _ name: String) {
            checks.append(["name": name, "passed": passed])
        }
        let request = AudioRequest(["action": "play", "sound": "youtube", "volume": 23,
                                    "trackID": "a", "playlistURL": "url", "sessionID": "s", "requestId": 7])
        check(request.action == .play && request.sound == "youtube" && request.volume == 23 && request.trackID == "a"
              && request.playlistURL == "url" && request.sessionID == "s" && request.requestId == 7,
              "Audio request decodes every wire field at the edge")
        let malformed = AudioRequest(["action": 7, "volume": "bad", "requestId": "bad"])
        check(malformed.action == .status && malformed.volume == nil && malformed.requestId == nil,
              "Malformed optional audio fields preserve legacy defaults")
        let status = NativeStatus(["volume": "bad", "remaining": false, "tracks": [false]])
        check(status.phase == "ready" && status.volume == 20 && status.remaining == nil && status.tracks.isEmpty,
              "Status decode preserves per-field defaults and optional remaining")
        check(Command(wireValue: "music-track:local:a")?.wireValue == "music-track:local:a"
              && Command(wireValue: "sound:youtube")?.wireValue == "sound:youtube"
              && Command(wireValue: "volume:37")?.wireValue == "volume:37", "Parameterized commands round trip")
        let restore = YouTubeRestore(["youtubeIndex": -4, "youtubeTime": -20,
                                      "youtubeShuffle": ["playlistID": "list", "bag": ["a", "b"], "cursor": 1]])
        check(restore.index == 0 && restore.time == 0 && restore.shuffle?.bag == ["a", "b"],
              "Persisted restore decodes and clamps position without changing JSON")
        var commandState = YouTubeState()
        commandState.volume = nil
        check(commandState.commandVolume == 20, "Missing player volume keeps commands safe")
        commandState.volume = .nan
        check(commandState.commandVolume == 20, "Non-finite player volume keeps commands safe")
        commandState.volume = 37
        check(commandState.commandVolume == 37, "Valid player volume is unchanged")
        let controller = YouTubeAudioController(playback: YouTubePlayback(
            connectionTimeout: 18, load: { _ in }, evaluate: { _, reply in reply(nil, nil) }, stop: {}))
        let playlistID = "PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi"
        controller.restore(YouTubeRestore(["youtubeIndex": 2, "youtubeTime": 42,
            "youtubeShuffle": ["playlistID": playlistID, "bag": ["a", "b", "c"], "cursor": 99,
                               "currentID": "b", "lastPlayedID": "a", "history": ["a"], "sessionID": "s"]]))
        let snapshot = controller.snapshot
        let shuffled = snapshot["shuffle"] as? [String: Any]
        check(snapshot["playlistIndex"] as? Int == 2 && snapshot["resumeTime"] as? Double == 42
              && shuffled?["cursor"] as? Int == 3 && shuffled?["currentID"] as? String == "b",
              "Restore retains position and IDs while clamping permutation cursor")
        controller.restore(YouTubeRestore(["youtubeShuffle": ["playlistID": playlistID, "bag": ["a", "a"], "cursor": 1]]))
        let duplicate = controller.snapshot["shuffle"] as? [String: Any]
        check((duplicate?["bag"] as? [String])?.isEmpty == true && duplicate?["cursor"] as? Int == 0,
              "Restore rejects duplicate saved IDs before clamping cursor")
        controller.restore(YouTubeRestore(["youtubeShuffle": ["playlistID": "different", "bag": ["x"]]]))
        check(((controller.snapshot["shuffle"] as? [String: Any])?["bag"] as? [String])?.isEmpty == true,
              "Restore ignores another playlist permutation")
        let result: [String: Any] = ["passed": checks.allSatisfy { $0["passed"] as? Bool == true }, "checks": checks]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        if result["passed"] as? Bool != true { exit(1) }
    }
}
