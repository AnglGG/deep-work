import Foundation
import SoundAdapter
import SoundDomain

@MainActor func audioChecks(_ root: URL, _ c: Checks) throws -> [String: Any] {
    let bundle = URL(fileURLWithPath: CommandLine.arguments[3]).appendingPathComponent("music")
    let deferred = try NativeSoundEngine(directory: root.appendingPathComponent("deferred"), bundledDirectory: bundle,
        outputMuted: true, youtube: OfflineYouTube(), deferBundledScan: true)
    try c.expect("Deferred bundled scan loads shipped music lazily on first access",
        deferred.tracks.count == 2 && deferred.tracks.allSatisfy { $0.id.hasPrefix("bundled:") })
    let bundled = try NativeSoundEngine(directory: root.appendingPathComponent("bundled"), bundledDirectory: bundle,
        outputMuted: true, youtube: OfflineYouTube())
    try c.expect("Both shipped music files are discovered with stable IDs", bundled.tracks.count == 2 && bundled.tracks.allSatisfy { $0.id.hasPrefix("bundled:") })
    for track in bundled.tracks {
        try bundled.send(.loadLocal(.music, track.id)); try bundled.send(.play)
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        try c.expect("Shipped track plays through real AVFoundation with zero gain: " + track.id,
            bundled.snapshot.playing && bundled.snapshot.currentTime > 0 && bundled.audioObservation["outputGain"] as? Float == 0)
        try bundled.send(.stop)
    }
    let directory = root.appendingPathComponent("audio")
    let source = root.appendingPathComponent("fixture.wav"), invalid = root.appendingPathComponent("broken.txt")
    try wave().write(to: source); try Data("not audio".utf8).write(to: invalid)
    let youtube = OfflineYouTube()
    let engine = try NativeSoundEngine(directory: directory, bundledDirectory: nil, outputMuted: true, youtube: youtube)
    let imported = try engine.importFiles([source, invalid])
    try c.expect("Real AVFoundation import separates rejected files", imported.imported.count == 1 && imported.rejected.count == 1)
    let id = imported.imported[0]
    try engine.send(.loadLocal(.music, id)); try engine.send(.play)
    try c.expect("Native audio plays muted", engine.snapshot.playing && engine.audioObservation["outputGain"] as? Float == 0)
    RunLoop.current.run(until: Date().addingTimeInterval(0.08))
    try c.expect("Native clock advances without web", engine.snapshot.currentTime > 0)
    try engine.send(.pause); let time = engine.snapshot.currentTime
    try engine.send(.play)
    try c.expect("Resume preserves playback position", engine.snapshot.playing && engine.snapshot.currentTime >= time)
    try engine.send(.seek(0.7))
    try c.expect("Real local seek", engine.snapshot.currentTime >= 0.7)
    try engine.send(.pause)
    let before = engine.snapshot.trackID
    do { try engine.send(.loadLocal(.music, "missing")); try c.expect("Missing track rejects", false) } catch {}
    try c.expect("Missing file selection preserves current ID", engine.snapshot.trackID == before)
    for kind in [SoundKind.white, .pink, .brown] {
        try engine.send(.loadLocal(kind, "")); try engine.send(.play)
        try c.expect("Noise loops muted: " + kind.rawValue, engine.snapshot.playing && engine.audioObservation["numberOfLoops"] as? Int == -1 && engine.audioObservation["outputGain"] as? Float == 0)
        try engine.send(.pause)
    }
    try engine.send(.loadLocal(.music, id)); try engine.send(.play)
    try engine.send(.connect("https://www.youtube.com/playlist?list=PLabcdefghij"))
    try engine.send(.play)
    try c.expect("YouTube stub owns playback after switching", engine.snapshot.playing && engine.audioObservation["playing"] as? Bool == false)
    try engine.send(.loadLocal(.music, id))
    try c.expect("Local selection excludes YouTube playback", !youtube.snapshot.playing)
    try engine.send(.stop)
    let restored = try NativeSoundEngine(directory: directory, bundledDirectory: nil, outputMuted: true, youtube: OfflineYouTube())
    try c.expect("Legacy local index restores stable ID", restored.tracks.map(\.id) == [id])
    return engine.audioObservation
}
