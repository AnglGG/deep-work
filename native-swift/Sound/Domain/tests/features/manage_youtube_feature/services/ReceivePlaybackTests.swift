import Foundation
@testable import SoundDomain

@MainActor func test_shouldNotifyOnce_whenEngineCallsBackDuringPlayback(_ c: Checks) throws {
    let engine = Player()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    sound.processing = true
    var notifications = 0
    sound.onChange = { notifications += 1 }
    sound.receivePlayback()
    try c.expect("Reentrant callbacks are suppressed", notifications == 0)
    sound.processing = false
    engine.snapshot.error = "Connection failed"
    sound.connecting = true
    sound.receivePlayback()
    try c.expect("Playback errors clear intent and notify", notifications == 1 && !sound.connecting && !sound.processing && sound.snapshot.message == "Connection failed")
}
