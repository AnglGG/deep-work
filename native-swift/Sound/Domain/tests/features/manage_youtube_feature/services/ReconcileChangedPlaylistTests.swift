import Foundation
@testable import SoundDomain

@MainActor func test_shouldKeepSelectedVideo_whenPlaylistReorders(_ c: Checks) throws {
    let engine = IndexedPlaylistPlayer()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    engine.onChange = nil
    sound.preferences.queue.ids = ["aaaaaaaaaaa", "bbbbbbbbbbb"]
    sound.preferences.queue.currentID = "bbbbbbbbbbb"
    engine.snapshot.playlist = ["bbbbbbbbbbb", "aaaaaaaaaaa", "aaaaaaaaaaa"]
    engine.snapshot.trackID = "aaaaaaaaaaa"
    let changed = try sound.reconcileChangedPlaylist(engine.snapshot)
    try c.expect("Reconciliation preserves selected identity", changed && engine.snapshot.trackID == "bbbbbbbbbbb" && sound.preferences.index == 0)
    let repeated = try sound.reconcileChangedPlaylist(engine.snapshot)
    try c.expect("Duplicate callbacks do not restart reconciliation", !repeated)
}
