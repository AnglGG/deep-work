import Foundation
@testable import SoundDomain

@MainActor func test_shouldStopWithExplanation_whenEveryVideoIsUnavailable(_ c: Checks) throws {
    let engine = Player()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    engine.onChange = nil
    sound.preferences.sound = .youtube
    sound.preferences.queue.ids = ["a"]
    engine.snapshot.trackID = "a"
    engine.snapshot.errorCode = 100
    engine.snapshot.playing = true
    let recovered = try sound.recoverUnavailableVideo(engine.snapshot)
    try c.expect("Exhausted recovery stops and explains", recovered && !engine.snapshot.playing && sound.snapshot.message == "No hay vídeos disponibles en esta lista.")
}
