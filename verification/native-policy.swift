import Foundation

@main
struct NativePolicyVerification {
    @MainActor
    static func main() throws {
        var checks: [[String: Any]] = []
        func check(_ passed: Bool, _ name: String) {
            checks.append(["name": name, "passed": passed])
        }
        let calendars = [["id": "good", "title": "Trabajo", "source": "Google"], ["title": "Sin ID"], ["id": "no-title"]]
        let configured = try CalendarSession.configuration(calendars: calendars, defaultID: "no-title", previous: "missing")
        check(configured["calendarID"] as? String == "good"
              && (configured["warning"] as? String)?.contains("Trabajo") == true,
              "Calendar selection skips malformed records and preserves fallback warning")
        do {
            _ = try CalendarSession.configuration(calendars: [["id": "bad"], ["title": "bad"]], defaultID: "", previous: "")
            check(false, "Malformed calendar records fail safely")
        } catch {
            check(error.localizedDescription == "no hay calendarios editables.", "Malformed calendar records fail safely")
        }
        let google = try CalendarSession.configuration(calendars: [["id": "local", "title": "Local"], calendars[0]], defaultID: "local", previous: "")
        check(google["calendarID"] as? String == "good", "Typed calendar selection retains Google preference")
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
        let controller = YouTubeAudioController(playback: MemoryYouTubePlayer())
        let playlistID = "PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe"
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
        controller.restore(YouTubeRestore(["youtubeIndex": 2, "youtubeTime": 42,
            "youtubeShuffle": ["playlistID": "PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi", "bag": ["x"],
                               "cursor": 1, "currentID": "x", "history": ["x"], "sessionID": "old"]]))
        let changedPlaylist = controller.snapshot
        let changedShuffle = changedPlaylist["shuffle"] as? [String: Any]
        check((changedShuffle?["bag"] as? [String])?.isEmpty == true
              && (changedShuffle?["history"] as? [String])?.isEmpty == true
              && changedShuffle?["cursor"] as? Int == 0 && changedShuffle?["currentID"] as? String == ""
              && changedShuffle?["sessionID"] as? String == ""
              && changedPlaylist["playlistIndex"] as? Int == 0 && changedPlaylist["resumeTime"] as? Double == 0
              && changedPlaylist["currentTime"] as? Double == 0,
              "Restore resets another playlist permutation, history and position")
        let player = MemoryYouTubePlayer()
        player.autoCompleteSelection = false
        let restored = YouTubeAudioController(playback: player)
        restored.restore(YouTubeRestore(["youtubeIndex": 1, "youtubeTime": 42,
            "youtubeShuffle": ["playlistID": playlistID, "bag": ["b", "c", "a"], "cursor": 1,
                               "currentID": "b", "lastPlayedID": "b", "sessionID": "s", "history": ["b"]]]))
        var play = AudioRequest(action: .play)
        play.sessionID = "s"
        restored.handle(play)
        restored.handle(AudioRequest(action: .status))
        check(restored.snapshot["resumeTime"] as? Double == 42 && !player.commands.contains("seek:42.0"),
              "Loading time zero and index minus one do not overwrite saved position")
        player.snapshot.playlistIndex = 1
        player.snapshot.videoID = "b"
        player.snapshot.playerState = 1
        restored.handle(AudioRequest(action: .status))
        check(player.commands.contains("playAt:1") && player.commands.contains("seek:42.0")
              && restored.snapshot["resumeTime"] as? Double == 42,
              "Matching ready recording seeks to saved second through the player interface")
        check(restored.snapshot["playing"] as? Bool == true, "Restore resumes requested playback after seek")
        restored.destroy()

        let memory = MemoryYouTubePlayer()
        let policy = YouTubeAudioController(playback: memory)
        policy.handle(play)
        policy.handle(AudioRequest(action: .status))
        var cycle = [policy.snapshot["videoID"] as? String ?? ""]
        for _ in 0..<2 {
            policy.handle(AudioRequest(action: .next))
            cycle.append(policy.snapshot["videoID"] as? String ?? "")
        }
        check(Set(cycle) == Set(["a", "b", "c"]), "Fake playback consumes each ID once in a shuffle cycle")
        policy.handle(AudioRequest(action: .next))
        check(policy.snapshot["videoID"] as? String != cycle.last, "Shuffle refill avoids the last played ID")
        policy.handle(AudioRequest(action: .previous))
        check(policy.snapshot["videoID"] as? String == cycle.last, "Previous revisits played history through the same interface")
        policy.handle(AudioRequest(action: .pause))
        check(memory.commands.last == "pause" && policy.snapshot["playing"] as? Bool == false,
              "Pause updates the player and policy without a web view")
        var volume = AudioRequest(action: .volume)
        volume.volume = 37
        policy.handle(volume)
        check(memory.commands.last == "volume:37.0" && policy.snapshot["volume"] as? Double == 37,
              "Typed volume uses the domain verb and returns a snapshot")
        memory.deferPoll = true
        policy.handle(AudioRequest(action: .status))
        let stale = memory.pendingPoll
        policy.destroy()
        stale?(memory.snapshot, nil)
        check(policy.snapshot["connected"] as? Bool == false && policy.snapshot["webViewAlive"] as? Bool == false,
              "A poll from an old generation cannot resurrect a destroyed player")

        var queue = YouTubeQueue()
        queue.restore(YouTubeShuffle(["playlistID": playlistID, "bag": ["a", "b", "c"], "cursor": 1,
                                      "history": ["a", "c"], "lastPlayedID": "a"]))
        queue.reconcile(["a", "b", "b", "d"])
        check(queue.playlist == ["a", "b", "d"] && queue.bag == ["a", "b", "d"]
              && queue.cursor == 1 && queue.history == ["a"],
              "Reconcile preserves consumed prefix and suffix, drops removed IDs and adds unique IDs")
        queue.restore(YouTubeShuffle(["playlistID": playlistID, "bag": ["b", "a"], "cursor": 1, "lastPlayedID": "a"]))
        queue.reconcile(["a", "b"])
        check(queue.next() == "b", "Already played sole remainder is consumed before refilling")
        var empty = YouTubeQueue()
        check(empty.next() == nil, "Empty playlist has no next recording")
        let wire = YouTubeState().wireValue
        check(Set(wire.keys) == Set(["playing", "connected", "engine", "sound", "volume", "currentTime", "duration",
                                    "trackName", "videoID", "videoURL", "tracks", "trackID", "error", "needsPermission"]),
              "Typed YouTube state retains the exact initial outgoing JSON keys")
        let malformedPlayer = YouTubePlayerSnapshot(["ready": true, "volume": "bad", "playlistIndex": "bad"])
        check(malformedPlayer.ready && malformedPlayer.volume == nil && malformedPlayer.playlistIndex == nil,
              "Player adapter decodes malformed optional fields without a force unwrap")
        let result: [String: Any] = ["passed": checks.allSatisfy { $0["passed"] as? Bool == true }, "checks": checks]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        if result["passed"] as? Bool != true { exit(1) }
    }
}
