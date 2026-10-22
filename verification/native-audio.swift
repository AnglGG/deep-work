import Foundation
import AVFoundation

@main
struct NativeAudioVerification {
    @MainActor
    static func main() async throws {
        let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "verification/runtime/native-audio")
        let root = output.appendingPathComponent("run-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var checks: [[String: Any]] = []
        func check(_ condition: @autoclosure () -> Bool, _ name: String, _ details: [String: Any] = [:]) throws {
            let passed = condition()
            checks.append(["name": name, "passed": passed, "details": details])
            if !passed { throw NSError(domain: "AudioVerification", code: 1, userInfo: [NSLocalizedDescriptionKey: name]) }
        }
        func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
        func num(_ state: [String: Any], _ key: String) -> Double { state[key] as? Double ?? -1 }
        func playing(_ state: [String: Any]) -> Bool { state["playing"] as? Bool ?? false }
        let library = root.appendingPathComponent("library", isDirectory: true)
        let bundle = root.appendingPathComponent("bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try wave(seconds: 0.28).write(to: bundle.appendingPathComponent("A.wav"))
        try wave(seconds: 0.34).write(to: bundle.appendingPathComponent("B.wav"))
        try Data("invalid audio".utf8).write(to: bundle.appendingPathComponent("Broken.wav"))
        let manifest: [[String: String]] = [["file": "A.wav", "title": "Pista A", "artist": "Fixture", "license": "CC0", "source": "https://example.com/a"]]
        try JSONSerialization.data(withJSONObject: manifest).write(to: bundle.appendingPathComponent("manifest.json"))
        let engine = LocalAudioController(directory: library, bundledDirectory: bundle, outputMuted: true)
        var diagnostics: [[String: Any]] = []
        engine.onDiagnostic = { event in
            diagnostics.append(event)
            if diagnostics.count > 512 { diagnostics.removeFirst() }
        }
        var emissions = 0
        engine.onChange = { _ in emissions += 1 }
        var failure: String?
        do {
            let initialTracks = engine.snapshot["tracks"] as? [[String: Any]] ?? []
            try check(initialTracks.count == 2 && initialTracks.first?["id"] as? String == "bundled:A.wav", "Only decodable bundled audio is listed, with stable IDs")
            try check(initialTracks.first?["title"] as? String == "Pista A" && initialTracks.first?["license"] as? String == "CC0", "Manifest attribution is retained")
            for colour in ["white", "pink", "brown"] {
                engine.handle(AudioRequest(["action": "play", "sound": colour, "volume": 0]))
                let before = engine.snapshot
                try await wait(0.22)
                let after = engine.snapshot
                try check(playing(after) && num(after, "currentTime") > num(before, "currentTime") + 0.1, "\(colour): real native playback clock advances with volume zero", after)
                try check(num(after, "duration") == 10 && after["numberOfLoops"] as? Int == -1, "\(colour): ten-second audio is configured to loop indefinitely")
                let saved = try Data(contentsOf: library.appendingPathComponent("Noise/\(colour)-v1.wav"))
                let rms = pcmRMS(saved)
                try check(abs(rms - 0.18) < 0.0001, "\(colour): cached PCM16 WAV preserves 0.18 RMS", ["rms": rms, "bytes": saved.count])
                engine.handle(AudioRequest(["action": "pause"]))
                let paused = num(engine.snapshot, "currentTime")
                try await wait(0.15)
                try check(!playing(engine.snapshot) && abs(num(engine.snapshot, "currentTime") - paused) < 0.02, "\(colour): pause freezes native playback clock")
                engine.handle(AudioRequest(["action": "play"]))
                try await wait(0.18)
                try check(playing(engine.snapshot) && num(engine.snapshot, "currentTime") > paused + 0.08, "\(colour): resume continues from paused position")
                engine.handle(AudioRequest(["action": "stop"]))
                try check(!playing(engine.snapshot) && num(engine.snapshot, "currentTime") == 0, "\(colour): stop rewinds")
            }
            engine.handle(AudioRequest(["action": "play", "sound": "pink", "volume": 0]))
            try await wait(10.3)
            try check(playing(engine.snapshot) && num(engine.snapshot, "currentTime") < 1, "Native noise remains playing after the ten-second loop boundary", engine.snapshot)
            engine.handle(AudioRequest(["action": "stop"]))
            engine.handle(AudioRequest(["action": "volume", "volume": 400]))
            try check(num(engine.snapshot, "volume") == 100, "Volume is clamped to 100")
            try check(engine.snapshot["outputMuted"] as? Bool == true && engine.snapshot["outputGain"] as? Float == 0, "Muted output stays zero even at logical volume 100", engine.snapshot)
            engine.handle(AudioRequest(["action": "volume", "volume": -20]))
            try check(num(engine.snapshot, "volume") == 0, "Volume is clamped to zero")
            engine.handle(AudioRequest(["action": "select", "trackID": "bundled:B.wav"]))
            try check(!playing(engine.snapshot) && engine.snapshot["trackID"] as? String == "bundled:B.wav", "Selection while paused stays paused")
            engine.handle(AudioRequest(["action": "next"]))
            try check(!playing(engine.snapshot) && engine.snapshot["trackID"] as? String == "bundled:A.wav", "Next wraps playlist while preserving paused state")
            engine.handle(AudioRequest(["action": "previous"]))
            try check(!playing(engine.snapshot) && engine.snapshot["trackID"] as? String == "bundled:B.wav", "Previous wraps playlist while preserving paused state")
            var sequence: [String] = []
            engine.onChange = { state in
                emissions += 1
                if state["playing"] as? Bool == true, let id = state["trackID"] as? String { sequence.append(id) }
            }
            engine.handle(AudioRequest(["action": "play", "sound": "music", "volume": 0, "trackID": "bundled:A.wav"]))
            let delegateDeadline = Date().addingTimeInterval(4)
            while !(sequence.contains("bundled:B.wav") && sequence.filter { $0 == "bundled:A.wav" }.count >= 2 && playing(engine.snapshot)), Date() < delegateDeadline {
                try await wait(0.05)
            }
            try check(sequence.contains("bundled:B.wav") && sequence.filter { $0 == "bundled:A.wav" }.count >= 2 && playing(engine.snapshot), "Real delegate completion advances and wraps the music playlist", ["sequence": sequence])
            engine.handle(AudioRequest(["action": "stop"]))

            let valid = root.appendingPathComponent("Mi canción.wav")
            try wave(seconds: 2).write(to: valid)
            let invalid = root.appendingPathComponent("invalid.wav")
            try Data("not a wave".utf8).write(to: invalid)
            let missing = root.appendingPathComponent("missing.wav")
            let imported = try engine.importFiles([invalid, valid, missing])
            try check(imported.imported.count == 1 && imported.rejected.count == 2, "Mixed import keeps valid audio and reports invalid/missing files", ["rejected": imported.rejected])
            try check(!(engine.snapshot["error"] as? String ?? "").isEmpty, "Partial rejection emits an explicit error")
            let localID = imported.imported[0]
            let restored = LocalAudioController(directory: library, bundledDirectory: bundle, outputMuted: true)
            let restoredTracks = restored.snapshot["tracks"] as? [[String: Any]] ?? []
            try check(restoredTracks.contains { $0["id"] as? String == localID && $0["title"] as? String == "Mi canción" }, "Atomic library index restores stable ID and original title")
            let indexData = try Data(contentsOf: library.appendingPathComponent("music-index.json"))
            let index = try JSONSerialization.jsonObject(with: indexData) as? [[String: Any]] ?? []
            try check(index.first?["originalName"] as? String == "Mi canción.wav", "Index retains original filename")
            restored.handle(AudioRequest(["action": "play", "sound": "music", "trackID": localID, "volume": 0]))
            try await wait(0.2)
            restored.handle(AudioRequest(["action": "pause"]))
            let pausedMusicTime = num(restored.snapshot, "currentTime")
            try await wait(0.15)
            try check(abs(num(restored.snapshot, "currentTime") - pausedMusicTime) < 0.02 && pausedMusicTime > 0.1, "Imported music pause preserves clock")
            restored.handle(AudioRequest(["action": "play"]))
            try await wait(0.15)
            try check(num(restored.snapshot, "currentTime") > pausedMusicTime + 0.07, "Imported music resumes without resetting position")
            restored.handle(AudioRequest(["action": "select", "trackID": "bundled:A.wav"]))
            try check(playing(restored.snapshot), "Selection while playing preserves playback")
            restored.handle(AudioRequest(["action": "select", "trackID": "does-not-exist"]))
            try check(!(restored.snapshot["error"] as? String ?? "").isEmpty && restored.snapshot["trackID"] as? String == "bundled:A.wav", "Invalid track reports error and preserves previous selection")
            restored.handle(AudioRequest(["action": "stop"]))
            if let filename = index.first?["file"] as? String {
                try FileManager.default.removeItem(at: library.appendingPathComponent("Music").appendingPathComponent(filename))
            }
            restored.handle(AudioRequest(["action": "play", "sound": "music", "trackID": localID]))
            try check(!playing(restored.snapshot) && !(restored.snapshot["error"] as? String ?? "").isEmpty, "Missing selected file reports error without claiming playback")
            restored.handle(AudioRequest(["action": "play", "sound": "invalid"]))
            try check(!(restored.snapshot["error"] as? String ?? "").isEmpty, "Unknown sounds do not escape handle as exceptions")
            let empty = LocalAudioController(directory: root.appendingPathComponent("empty"), bundledDirectory: nil, outputMuted: true)
            empty.handle(AudioRequest(["action": "play", "sound": "music", "volume": 0]))
            try check(!playing(empty.snapshot) && !(empty.snapshot["error"] as? String ?? "").isEmpty, "Empty music library reports error")
            var actionEmissions = 0
            empty.onChange = { _ in actionEmissions += 1 }
            let actions: [[String: Any]] = [["action": "status"], ["action": "play", "sound": "invalid"],
                                          ["action": "pause"], ["action": "stop"], ["action": "volume", "volume": 0],
                                          ["action": "select", "trackID": "missing"], ["action": "next"],
                                          ["action": "previous"], ["action": "volume"], ["action": "unknown"]]
            var everyActionEmitted = true
            for action in actions {
                let before = actionEmissions
                empty.handle(AudioRequest(action))
                everyActionEmitted = everyActionEmitted && actionEmissions == before + 1
            }
            let beforeImport = actionEmissions
            try empty.importFiles([])
            try check(everyActionEmitted && actionEmissions == beforeImport + 1, "Every action and import emits exactly one status including errors", ["actions": actions.count, "emissions": actionEmissions])
            let damagedLibrary = root.appendingPathComponent("damaged")
            try FileManager.default.createDirectory(at: damagedLibrary, withIntermediateDirectories: true)
            try Data("broken index".utf8).write(to: damagedLibrary.appendingPathComponent("music-index.json"))
            let damaged = LocalAudioController(directory: damagedLibrary, bundledDirectory: bundle, outputMuted: true)
            try check((damaged.snapshot["tracks"] as? [[String: Any]])?.count == 2 && !(damaged.snapshot["error"] as? String ?? "").isEmpty, "Damaged user index reports error while bundled library stays available")
            damaged.handle(AudioRequest(["action": "play", "sound": "music", "trackID": "", "volume": 0]))
            try check(playing(damaged.snapshot) && damaged.snapshot["trackID"] as? String == "bundled:A.wav", "Empty requested music ID uses the initial selection")
            damaged.handle(AudioRequest(["action": "stop"]))
            let player = MemoryYouTubePlayer()
            let youtube = YouTubeAudioController(playback: player, makePlayback: { MemoryYouTubePlayer() })
            let playback = PlaybackCoordinator(audio: engine, youtube: youtube)
            var updates = 0
            playback.onChange = { updates += 1 }
            playback.handle(AudioRequest(["action": "play", "sound": "white", "volume": 0]))
            try check(playing(playback.snapshot), "Coordinator routes local playback to the muted engine")
            playback.handle(AudioRequest(["action": "play", "sound": "youtube", "volume": 0]))
            try check(!playing(engine.snapshot) && playback.snapshot["engine"] as? String == "youtube", "YouTube selection pauses local audio and changes the published provider")
            let youtubeUpdates = updates
            engine.handle(AudioRequest(["action": "status"]))
            try check(updates == youtubeUpdates, "Inactive local engine cannot publish over YouTube status")
            playback.handle(AudioRequest(["action": "status", "sound": "white"]))
            try check(playback.snapshot["engine"] as? String != "youtube" && player.commands.contains("stop"), "Returning to local playback destroys the YouTube player")
            let localUpdates = updates
            playback.poll()
            try check(updates == localUpdates + 1, "Local polling publishes through the coordinator callback")
            engine.handle(AudioRequest(["action": "stop"]))

        } catch { failure = error.localizedDescription }
        engine.handle(AudioRequest(["action": "stop"]))
        var report: [String: Any] = ["passed": failure == nil, "checks": checks, "root": root.path, "systemVolumeChanged": false, "playbackVolume": 0, "diagnostics": diagnostics]
        if let failure { report["error"] = failure }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let reportURL = output.appendingPathComponent("native-audio-report.json")
        try data.write(to: reportURL, options: .atomic)
        print(String(data: data, encoding: .utf8)!)
        if failure != nil { exit(1) }
    }

    private static func wave(seconds: Double) -> Data {
        let rate = 48_000, frames = Int(seconds * Double(rate))
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func u16(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        func u32(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        text("RIFF"); u32(UInt32(36 + frames * 2)); text("WAVEfmt "); u32(16)
        u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        text("data"); u32(UInt32(frames * 2)); data.append(Data(repeating: 0, count: frames * 2))
        return data
    }

    private static func pcmRMS(_ data: Data) -> Double {
        let bytes = [UInt8](data.dropFirst(44))
        var sum = 0.0
        for i in stride(from: 0, to: bytes.count, by: 2) {
            let value = Double(Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)) / 32767
            sum += value * value
        }
        return sqrt(sum / Double(bytes.count / 2))
    }
}
