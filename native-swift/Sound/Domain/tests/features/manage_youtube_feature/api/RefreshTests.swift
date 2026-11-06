import Foundation
@testable import SoundDomain

@MainActor func test_shouldPublishEngineError_whenRefreshReceivesFailure(_ c: Checks) throws {
    let engine = Player()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    engine.snapshot.error = "Offline"
    sound.refresh()
    try c.expect("Refresh publishes the engine error", sound.snapshot.message == "Offline")
}
