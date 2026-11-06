import Foundation
@testable import SoundDomain

@MainActor func test_shouldCheckpointProgress_whenPlaybackAdvances(_ c: Checks) throws {
    let storage = MemorySettings()
    let sound = try SoundController(storage: storage, engine: Player(), audioControl: SessionControl(), permute: { $0 })
    var status = SoundPlayback()
    status.playlist = ["a", "b"]
    status.trackID = "a"
    status.playing = true
    try sound.savePlayback(status)
    let initialWrites = storage.writes
    status.currentTime = 4
    try sound.savePlayback(status)
    try c.expect("Subcheckpoint progress does not persist", storage.writes == initialWrites)
    status.currentTime = 5
    try sound.savePlayback(status)
    try c.expect("Five-second checkpoint persists", storage.writes == initialWrites + 1 && sound.preferences.time == 5)
    status.currentTime = 6
    status.playing = false
    try sound.savePlayback(status)
    try c.expect("Pause flushes immediately", sound.preferences.time == 6)
    storage.fails = true
    status.currentTime = 9
    var failed = false
    do { try sound.savePlayback(status) } catch { failed = true }
    try c.expect("Failed checkpoint retains committed preference", failed && sound.preferences.time == 6)
}
