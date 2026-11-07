import Foundation
@testable import SoundDomain

@MainActor func test_shouldRetainConfirmedSource_whenConnectionFails(_ c: Checks) throws {
    let engine = Player()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    try sound.add("https://youtu.be/aaaaaaaaaaa")
    let confirmed = sound.snapshot.youtubeURL
    engine.fails = true
    var failed = false
    do { try sound.selectSource("video:aaaaaaaaaaa") } catch { failed = true }
    try c.expect("Failed connection retains confirmed URL", failed && sound.snapshot.youtubeURL == confirmed && sound.pendingSource == nil)
}
