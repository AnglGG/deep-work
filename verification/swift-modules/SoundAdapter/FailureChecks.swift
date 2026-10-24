import Foundation
import SoundAdapter
import SoundDomain
import Infrastructure

@MainActor func failureChecks(_ root: URL, _ c: Checks) throws {
    let folder = root.appendingPathComponent("import-failure")
    let engine = try NativeSoundEngine(directory: folder, bundledDirectory: nil, outputMuted: true, youtube: OfflineYouTube())
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("music-index.json"), withIntermediateDirectories: false)
    do {
        _ = try engine.importFiles([root.appendingPathComponent("fixture.wav")])
        try c.expect("Failed index commit throws", false)
    } catch {}
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Music").path)
    try c.expect("Index failure rolls back copied files and memory", engine.tracks.isEmpty && files.isEmpty)
    let corrupt = root.appendingPathComponent("corrupt-index")
    try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
    try Data("invalid".utf8).write(to: corrupt.appendingPathComponent("music-index.json"))
    do {
        _ = try NativeSoundEngine(directory: corrupt, bundledDirectory: nil, outputMuted: true, youtube: OfflineYouTube())
        try c.expect("Corrupt index must not silently become empty", false)
    } catch {}
    let document = CompatibleDocument.open(directory: root.appendingPathComponent("document"))
    let sound = try SoundController(storage: document.soundSettings(), engine: engine, audioControl: SessionControl())
    let original = sound.snapshot.volume
    let file = root.appendingPathComponent("document/state.json"), backup = root.appendingPathComponent("document/fixture-saved.json")
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    do { try sound.setVolume(91); try c.expect("Failed document write throws", false) } catch {}
    try c.expect("Failed settings write retains confirmed sound state", sound.snapshot.volume == original)
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: backup, to: file)
    try document.progressSettings().apply(SoundPatch(["dailyGoalMin": .integer(150)]))
    try sound.setVolume(original)
    let values = try document.progressSettings().load()
    try c.expect("Retry mixes interleaved confirmed writes", values["dailyGoalMin"] == .integer(150))
}
