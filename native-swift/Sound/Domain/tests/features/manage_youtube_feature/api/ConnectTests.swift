import Foundation
@testable import SoundDomain

@MainActor func test_shouldCaptureResumePosition_whenConnectionStarts(_ c: Checks) throws {
    let engine = Player()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    engine.onChange = nil
    sound.sessionRunning = true
    sound.preferences.index = 2
    sound.preferences.time = 37
    try sound.connect()
    try c.expect("Connect retains session intent and position", sound.connecting && sound.resumePosition?.1 == 2 && sound.resumePosition?.2 == 37)
    try c.expect("Connect sends confirmed URL", engine.sourceURL == sound.snapshot.youtubeURL)
}
