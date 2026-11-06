import Foundation
@testable import SoundDomain

@MainActor func test_shouldRestoreOriginalPlaylistPosition_whenDuplicateIDsExist(_ c: Checks) throws {
    let engine = IndexedPlaylistPlayer()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    engine.onChange = nil
    try engine.send(.connect(sound.preferences.youtubeURL))
    sound.connecting = true
    sound.preferences.shuffle = false
    sound.resumePosition = ("bbbbbbbbbbb", 1, 37)
    try sound.resumeConnection(engine.snapshot)
    try c.expect("Resume resolves original index and seeks before play", engine.snapshot.trackID == "bbbbbbbbbbb" && engine.snapshot.currentTime == 37 && engine.snapshot.playing)
    try c.expect("Resume consumes saved intent once", !sound.connecting && sound.resumePosition == nil)
}
