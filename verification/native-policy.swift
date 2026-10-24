import Foundation

@main
struct NativePolicyVerification {
    @MainActor
    static func clockChecks(_ check: (Bool, String) -> Void) {
        var pulses = 0
        let clock = RuntimeClock { pulses += 1 }
        check(pulses == 0, "Runtime clock does not pulse before start")
        clock.start()
        clock.start()
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        check(pulses == 1, "Repeated load/start replaces the previous one-second common-mode timer")
        clock.stop()
        clock.stop()
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        check(pulses == 1, "Repeated stop cancels subsequent pulses")
        clock.start()
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        check(pulses == 2, "Stopped clock restarts with one timer")
        clock.stop()

        var running = false, polls = 0, ticks = 0
        var order: [String] = []
        let activityClock = RuntimeClock {
            polls += 1
            order.append("poll")
            if running { ticks += 1; order.append("tick") }
        }
        activityClock.updateActivity(running: false, audioPlaying: false)
        activityClock.start()
        for (name, sessionRunning, audioPlaying) in [
            ("idle", false, false),
            ("paused-pauseSound-true", false, false),
            ("paused-pauseSound-false", false, true),
            ("running-without-audio", true, false),
            ("hidden-running", true, true),
            ("minimized-running", true, true),
            ("forced-pause", false, false)
        ] {
            running = sessionRunning
            let previousPolls = polls, previousTicks = ticks
            order = []
            // Repeated status reports must neither duplicate nor postpone the timer.
            for _ in 0..<5 {
                activityClock.updateActivity(running: running, audioPlaying: audioPlaying)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(1.15))
            let expectedPolls = running || audioPlaying ? 1 : 0
            let expectedTicks = running ? 1 : 0
            check(polls - previousPolls == expectedPolls && ticks - previousTicks == expectedTicks,
                  "Runtime activity \(name): polls=\(polls - previousPolls), ticks=\(ticks - previousTicks)")
            check(order == (running ? ["poll", "tick"] : audioPlaying ? ["poll"] : []),
                  "Runtime activity \(name) preserves poll before effective session tick")
        }
        let pausedPolls = polls
        activityClock.start()
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        check(polls == pausedPolls, "Reload while idle does not recreate an unnecessary pulse")
        running = true
        activityClock.updateActivity(running: true, audioPlaying: false)
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        check(polls == pausedPolls + 1, "Session resume restarts the clock without another page load")
        activityClock.stop()
        activityClock.updateActivity(running: true, audioPlaying: true)
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        check(polls == pausedPolls + 1, "Late status cannot restart a stopped lifecycle clock")
    }

    @MainActor
    static func pollingChecks(_ check: (Bool, String) -> Void) throws {
        let player = MemoryYouTubePlayer()
        let controller = YouTubeAudioController(playback: player)
        var play = AudioRequest(action: .play)
        play.sessionID = "front2"
        play.youtubeShuffleEnabled = false
        controller.handle(play)
        controller.handle(AudioRequest(action: .status))
        var snapshots: [[String: Any]] = []
        var polls = 0
        controller.onDiagnostic = { info in
            if info["event"] as? String == "poll-result" { polls += 1 }
        }
        controller.onChange = { snapshots.append($0) }
        var phases: [[String: Any]] = []
        for phase in ["playing", "paused", "resumed"] {
            if phase == "paused" { controller.handle(AudioRequest(action: .pause)) }
            if phase == "resumed" { controller.handle(play) }
            snapshots = []
            polls = 0
            for _ in 0..<12 {
                if phase != "paused" { player.snapshot.currentTime = (player.snapshot.currentTime ?? 0) + 0.5 }
                controller.handle(AudioRequest(action: .status))
            }
            phases.append(["phase": phase, "polls": polls, "publications": snapshots.count, "snapshots": snapshots])
            check(polls == 12, "\(phase): every poll still reaches the player and returns a ready snapshot")
            check(snapshots.count == (phase == "paused" ? 0 : 12), "\(phase): publish every changed position, no identical paused snapshots")
        }
        snapshots = []
        var explicitStatus = AudioRequest(action: .status)
        explicitStatus.requestId = 7
        controller.handle(explicitStatus)
        check(snapshots.count == 1, "Explicit unchanged status still confirms the web request")
        snapshots = []
        controller.handle(play)
        check(snapshots.count == 1, "Already-playing command still confirms playback intent")
        snapshots = []
        var volume = AudioRequest(action: .volume)
        volume.volume = player.snapshot.volume
        controller.handle(volume)
        check(snapshots.count == 1, "Unchanged volume command still confirms its result")
        // Hold a periodic poll at the adapter boundary, then issue a no-op command.
        // The command's own poll is coalesced; its reply must use the in-flight result.
        for action in [AudioAction.play, .status, .volume] {
            snapshots = []
            player.deferPoll = true
            controller.handle(AudioRequest(action: .status))
            let pending = player.pendingPoll
            var request = AudioRequest(action: action)
            request.requestId = 8
            request.sessionID = "front2"
            request.volume = player.snapshot.volume
            controller.handle(request)
            check(snapshots.isEmpty, "\(action): command waits for the in-flight snapshot")
            player.deferPoll = false
            pending?(player.snapshot, nil)
            check(snapshots.count == 1, "\(action): identical in-flight snapshot confirms exactly once")
            controller.handle(AudioRequest(action: .status))
            check(snapshots.count == 1, "\(action): confirmation does not force subsequent periodic publications")
        }
        controller.handle(AudioRequest(action: .pause))
        snapshots = []
        player.snapshot.currentTime = 42.125
        controller.handle(AudioRequest(action: .status))
        check(snapshots.count == 1 && controller.snapshot["resumeTime"] as? Double == 42.125,
              "Paused position changes retain exact restoration precision")
        controller.destroy()
        let output = URL(fileURLWithPath: CommandLine.arguments[1] + ".front2.json")
        try JSONSerialization.data(withJSONObject: phases, options: [.prettyPrinted, .sortedKeys]).write(to: output)
    }

    @MainActor
    static func main() async throws {
        var checks: [[String: Any]] = []
        func check(_ passed: Bool, _ name: String) {
            checks.append(["name": name, "passed": passed])
        }
        try pollingChecks(check)
        clockChecks(check)
        check(HapticRequest(["kind": "step"])?.kind == .step
              && HapticRequest(["kind": "detent"])?.kind == .detent, "Haptic requests decode supported kinds")
        for invalid: Any in [[:], ["kind": "other"], ["kind": 2], ["kind": "step", "extra": "x"], "step", ["step"]] {
            check(HapticRequest(invalid) == nil, "Malformed haptic payload is rejected: \(invalid)")
        }
        let notifier = CalendarChangeNotifier(delay: 20_000_000)
        var calendarChanges: [CalendarChangeReason] = []
        notifier.onChange = { calendarChanges.append($0) }
        for _ in 0..<5 { notifier.changed() }
        try await Task.sleep(nanoseconds: 60_000_000)
        check(calendarChanges == [.storeChanged], "Calendar store changes debounce to one typed notice")
        notifier.changed()
        try await Task.sleep(nanoseconds: 60_000_000)
        check(calendarChanges.count == 2, "Calendar debounce accepts subsequent source arrivals")
        notifier.changed()
        notifier.suppressOwnChanges(for: 0.08)
        for _ in 0..<5 { notifier.changed() }
        try await Task.sleep(nanoseconds: 60_000_000)
        check(calendarChanges.count == 2, "Own reset and writes cancel pending notices and suppress notification storms")
        try await Task.sleep(nanoseconds: 40_000_000)
        try await Task.sleep(nanoseconds: 60_000_000)
        check(calendarChanges.count == 3, "Changes inside own-write window are deferred, never lost")
        let rangeNow = Date(timeIntervalSince1970: 1_800_000_000)
        let defaultRange = try CalendarSession.readRange([:], now: rangeNow)
        check(defaultRange.start == rangeNow && defaultRange.end.timeIntervalSince(rangeNow) == 7 * 86400, "Default read range retains seven days")
        let explicitRange = try CalendarSession.readRange(["start": "2026-10-23T00:00:00Z", "end": "2026-10-25T00:00:00.000Z"])
        check(explicitRange.end.timeIntervalSince(explicitRange.start) == 2 * 86400, "Read range supports explicit ISO timestamps")
        for invalid: [String: Any] in [["start": "invalid"], ["end": 3], ["start": "2026-10-25T00:00:00Z", "end": "2026-10-23T00:00:00Z"], ["start": "2020-01-01T00:00:00Z", "end": "2030-01-01T00:00:00Z"]] {
            do { _ = try CalendarSession.readRange(invalid); check(false, "Invalid range rejected") }
            catch { check(true, "Invalid range rejected") }
        }
        let readable = try CalendarSession.configuration(calendars: [["id": "read", "title": "Read only", "writable": "false"], ["id": "write", "title": "Write"]], defaultID: "read", previous: "read")
        check(readable["calendarID"] as? String == "write" && (readable["calendars"] as? [[String: String]])?.count == 2, "Read-only calendars are visible choices but never write destinations")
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

        // Exhaustive bag rules belong at the real queue interface, without WebKit polling.
        let fullList = (0..<91).map { "stubvideo" + String(format: "%02d", $0) }
        var fullQueue = YouTubeQueue()
        fullQueue.reconcile(fullList)
        func consume(_ queue: inout YouTubeQueue) -> [String] {
            (0..<91).compactMap { _ in
                guard let id = queue.next() else { return nil }
                queue.select(id); queue.didPlay()
                return id
            }
        }
        let firstBag = consume(&fullQueue)
        let secondBag = consume(&fullQueue)
        check(firstBag.count == 91 && Set(firstBag) == Set(fullList),
              "A 91-video bag contains every ID exactly once")
        check(secondBag.count == 91 && Set(secondBag) == Set(fullList) && secondBag.first != firstBag.last,
              "A second 91-video bag is complete and never repeats across the cycle boundary")
        check(fullQueue.cursor == 91, "Both complete bags consume their full permutation")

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
        var ordered = YouTubeQueue()
        ordered.reconcile(["a", "b", "c"])
        ordered.setShuffle(false)
        check(ordered.next() == "a", "Ordered playback starts at the first playlist item")
        ordered.select("b")
        check(ordered.next() == "c", "Ordered next continues from the current item")
        ordered.select("c")
        check(ordered.next() == "a" && ordered.previousID() == "b", "Ordered controls wrap and previous follows playlist order")
        ordered.setShuffle(true)
        check(ordered.next() != "c", "Enabling shuffle excludes the current item from the new bag")
        let modePlayer = MemoryYouTubePlayer()
        let modePolicy = YouTubeAudioController(playback: modePlayer)
        modePolicy.handle(play)
        modePolicy.handle(AudioRequest(action: .status))
        let beforeMode = modePlayer.commands
        let beforeID = modePolicy.snapshot["videoID"] as? String
        var mode = AudioRequest(action: .shuffleMode)
        mode.youtubeShuffleEnabled = false
        modePolicy.handle(mode)
        check(modePlayer.commands == beforeMode && modePolicy.snapshot["videoID"] as? String == beforeID,
              "Changing mode sends no playback command and keeps the current recording")
        mode.youtubeShuffleEnabled = true
        modePolicy.handle(mode)
        check(modePlayer.commands == beforeMode && modePolicy.snapshot["videoID"] as? String == beforeID,
              "Enabling shuffle also leaves playback untouched")
        mode.youtubeShuffleEnabled = false
        modePolicy.handle(mode)
        modePolicy.handle(AudioRequest(action: .next))
        let originalIndex = modePlayer.snapshot.playlist.firstIndex(of: beforeID ?? "") ?? 0
        check(modePlayer.snapshot.playlistIndex == (originalIndex + 1) % 3, "Next after mode change follows playlist order")
        modePolicy.handle(AudioRequest(action: .pause))
        let pausedCommands = modePlayer.commands
        mode.youtubeShuffleEnabled = true
        modePolicy.handle(mode)
        check(modePlayer.commands == pausedCommands && modePolicy.snapshot["playing"] as? Bool == false,
              "Changing shuffle during pause never starts playback")
        modePolicy.destroy()
        let custom = YouTubeAudioController(playback: MemoryYouTubePlayer())
        custom.restore(YouTubeRestore(["youtubeURL": "https://youtu.be/video?list=PL1234567890&si=x", "youtubeShuffleEnabled": false]))
        check(custom.snapshot["playlistURL"] as? String == "https://www.youtube.com/playlist?list=PL1234567890"
              && custom.snapshot["youtubeShuffleEnabled"] as? Bool == false, "Custom playlist and ordered mode survive restore")
        check(YouTubeList.id("https://youtube.com.evil/playlist?list=PL1234567890") == nil
              && YouTubeList.id("https://youtube.com/playlist?list=PL1234567890&list=PL9999999999") == nil,
              "Native playlist boundary rejects hosts and ambiguous IDs")
        check(YouTubeList.id("https://music.youtube.com/watch?v=dQw4w9WgXcQ") == "video:dQw4w9WgXcQ"
              && YouTubeList.url("video:dQw4w9WgXcQ") == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
              && YouTubeList.id("https://youtu.be/dQw4w9WgXcQ?list=PL1234567890") == "PL1234567890"
              && YouTubeList.id("https://youtu.be/short") == nil
              && YouTubeList.id("https://youtube.com/playlist?v=dQw4w9WgXcQ") == nil,
              "Video and Music URLs retain source identity; list takes precedence")
        for host in ["youtube.com", "www.youtube.com", "m.youtube.com"] {
            for query in ["", "?si=xyz"] {
                let source = "https://\(host)/shorts/dQw4w9WgXcQ\(query)"
                check(YouTubeList.id(source) == "video:dQw4w9WgXcQ"
                      && YouTubeList.url(YouTubeList.id(source)!) == "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
                      "Shorts share the canonical video selection with web: \(source)")
            }
        }
        check(YouTubeList.id("https://youtube.com/shorts/dQw4w9WgXcQ/extra") == nil
              && YouTubeList.id("https://youtube.com/shorts/dQw4w9WgXcQ?list=PL1234567890") == nil,
              "Native Shorts boundary rejects extra path segments and ambiguous lists")
        custom.restore(YouTubeRestore(["youtubeURL": "https://youtube.com/shorts/dQw4w9WgXcQ?si=xyz", "youtubeTime": 42]))
        check(custom.snapshot["playlistURL"] as? String == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
              && custom.snapshot["resumeTime"] as? Double == 42,
              "Last single-video selection and position survive native restore")
        check(YouTubeList.title(in: #"{"playlistMetadataRenderer":{"title":"Study \"night\" \u0026 focus"}}"#) == "Study \"night\" & focus",
              "Playlist metadata decodes escaped quotes and entities from the actual playlist renderer")
        check(YouTubeList.title(in: #"{"videoDetails":{"title":"Not a playlist title"}}"#) == nil,
              "Missing playlist metadata never substitutes a video or page title")
        let wire = YouTubeState().wireValue
        check(Set(wire.keys) == Set(["playlistTitle", "playing", "connected", "engine", "sound", "volume", "currentTime", "duration",
                                    "trackName", "videoID", "videoURL", "tracks", "trackID", "error", "needsPermission"]),
              "Typed YouTube state retains the exact initial outgoing JSON keys")
        let malformedPlayer = YouTubePlayerSnapshot(["ready": true, "volume": "bad", "playlistIndex": "bad"])
        check(malformedPlayer.ready && malformedPlayer.volume == nil && malformedPlayer.playlistIndex == nil,
              "Player adapter decodes malformed optional fields without a force unwrap")
        let occurrence: [String: Any] = ["eventID": "recurring", "calendarID": "good", "title": "Work", "isOwn": true,
            "start": "2026-10-21T09:00:00.000Z", "end": "2026-10-21T10:00:00.000Z", "recurrent": true]
        let exposed = CalendarOccurrence.expose(occurrence)
        let edit: [String: Any] = ["event": exposed, "expectedVersion": exposed["version"]!, "scope": "thisEvent"]
        try CalendarOccurrence.validate(edit, current: occurrence)
        check((exposed["occurrenceKey"] as? String)?.contains("@2026") == true, "Occurrences carry original start and a version")
        var writes = 0
        for request in [["scope": "futureEvents"], ["scope": "invalid"]] {
            do { _ = try CalendarOccurrence.scope(request); writes += 1 } catch {}
        }
        do { try CalendarOccurrence.validateDeletion(occurrence); writes += 1 } catch {}
        check(writes == 0, "Unsupported scopes and recurrent deletion reject before the write adapter")
        try CalendarOccurrence.validateDeletion(["recurrent": false])
        check(try CalendarOccurrence.scope([:]) == "thisEvent", "Normal deletion and single-occurrence writes remain supported")
        var changedOccurrence = occurrence; changedOccurrence["title"] = "Changed"
        check((try? CalendarOccurrence.validate(edit, current: changedOccurrence)) == nil, "Optimistic writes reject concurrent title changes")
        changedOccurrence = occurrence; changedOccurrence["hasOtherAttendees"] = true
        check((try? CalendarOccurrence.validate(edit, current: changedOccurrence)) == nil, "Native edit boundary rejects guests even with a forged web ownership flag")
        changedOccurrence = occurrence; changedOccurrence["url"] = "deepwork://session/a/1"
        check((try? CalendarOccurrence.validate(edit, current: changedOccurrence)) == nil, "Generic mutations cannot bypass session ownership")
        check((try? CalendarOccurrence.fields(["fields": ["title": "", "start": "bad", "end": "bad"]])) == nil,
              "Occurrence fields reject empty titles and malformed dates")
        let plan: [String: Any] = ["eventID": "planned", "calendarID": "good", "start": "2026-10-21T09:00:00.000Z", "end": "2026-10-21T10:30:00.000Z", "notes": "Original"]
        let linked: [String: Any] = ["id": "session", "plannedEvent": plan, "startedAt": "2026-10-21T09:12:00.000Z", "endedAt": "2026-10-21T10:20:00.000Z", "elapsedMs": 4080000.0]
        let recorded = try CalendarSession.plannedWrite(linked, current: plan, restoring: false)
        check(recorded["start"] == linked["startedAt"] as? String && recorded["notes"]!.contains("Original") && recorded["notes"]!.contains(plan["start"] as! String), "Linked close preserves the original plan in notes")
        check(!CalendarSession.sameDate("bad", "also bad"), "Invalid calendar dates never compare as the current time")
        var rounded = recorded
        rounded["start"] = "2026-10-21T09:12:00.500Z"
        check(try CalendarSession.plannedWrite(linked, current: rounded, restoring: true)["start"] == plan["start"] as? String,
              "Linked comparisons tolerate subsecond calendar date normalization")
        var opening = linked
        opening["segmentIndex"] = 1
        opening["segmentOpen"] = true
        opening["endedAt"] = "2026-10-21T10:30:00.000Z"
        let live = try CalendarSession.plannedWrite(opening, current: plan, restoring: false)
        var recovered = linked
        recovered["calendarAttempt"] = opening
        let corrected = try CalendarSession.plannedWrite(recovered, current: live, restoring: false)
        check(live["notes"]!.contains("En curso") && corrected["end"] == linked["endedAt"] as? String,
              "Checkpoint recovery corrects an open planned write after a lost acknowledgement")
        let repeated = try CalendarSession.plannedWrite(linked, current: recorded, restoring: false)
        check(repeated == recorded, "Linked retry after lost acknowledgement is idempotent")
        let original = try CalendarSession.plannedWrite(linked, current: recorded, restoring: true)
        check(original["start"] == plan["start"] as? String && original["notes"] == "Original", "Linked delete restores exact original dates and notes")
        do {
            _ = try CalendarSession.plannedWrite(linked, current: ["start": plan["start"]!, "end": plan["end"]!, "notes": "External edit"], restoring: false)
            check(false, "Linked synchronization refuses external edits")
        } catch { check(true, "Linked synchronization refuses external edits") }
        check(CalendarSession.ownedWithoutGuests(["isOwn": true]), "Own private editable event can be rewritten")
        for event: [String: Any] in [["isOwn": false], ["isOwn": true, "hasOtherAttendees": true], ["isOwn": true, "editable": false]] {
            check(!CalendarSession.ownedWithoutGuests(event), "Foreign, invited or read-only event stays intact")
        }
        var segment = linked; segment.removeValue(forKey: "plannedEvent")
        let fields = CalendarSession.segmentFields(segment)
        segment["calendarEvent"] = CalendarSession.writtenReference(fields)
        try CalendarSession.validateSegmentWrite(segment, current: fields)
        for key in ["title", "notes", "start", "end"] {
            var edited = fields; edited[key] = "External edit"
            do { try CalendarSession.validateSegmentWrite(segment, current: edited); check(false, "External segment edit refuses overwrite: \(key)") }
            catch { check(true, "External segment edit refuses overwrite: \(key)") }
        }
        var moveEvent = plan; moveEvent["isOwn"] = true
        let moveRequest: [String: Any] = ["event": moveEvent, "start": "2026-10-21T11:00:00.000Z", "end": "2026-10-21T12:30:00.000Z"]
        check(try CalendarSession.moveFields(moveRequest, current: moveEvent)["start"] == "2026-10-21T11:00:00.000Z", "Move preserves duration of a private own occurrence")
        for change: [String: Any] in [["hasOtherAttendees": true], ["isOwn": false], ["editable": false], ["notes": "External edit"], ["start": "2026-10-21T08:00:00.000Z"]] {
            var changed = moveEvent; changed.merge(change) { _, new in new }
            do { _ = try CalendarSession.moveFields(moveRequest, current: changed); check(false, "Move refuses unsafe or stale event") }
            catch { check(true, "Move refuses unsafe or stale event") }
        }
        let now = CalendarSession.date("2026-10-21T09:30:00.000Z")
        var allDay = plan; allDay["allDay"] = true
        var own = plan; own["url"] = "deepwork://session/own"
        var other = plan; other["calendarID"] = "other"
        let upcoming = CalendarSession.upcoming([allDay, own, other, plan], calendarID: "good", now: now)
        check(upcoming?["eventID"] as? String == "planned", "Upcoming includes the current block and excludes all-day, owned and other-calendar events")
        check(CalendarSession.upcoming([plan], calendarID: "good", now: now.addingTimeInterval(86400)) == nil, "Upcoming excludes ended events")
        let result: [String: Any] = ["passed": checks.allSatisfy { $0["passed"] as? Bool == true }, "checks": checks]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        if result["passed"] as? Bool != true { exit(1) }
    }
}
