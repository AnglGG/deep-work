import Foundation
@testable import SoundDomain

@MainActor func test_shouldUseOriginalIndex_whenQueueDeduplicatesPlaylist(_ c: Checks) throws {
    let engine = IndexedPlaylistPlayer()
    let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
    engine.onChange = nil
    try engine.send(.connect(sound.preferences.youtubeURL))
    sound.preferences.shuffle = false
    sound.preferences.queue.reconcile(engine.snapshot.playlist, permute: { $0 })
    sound.preferences.queue.currentID = "aaaaaaaaaaa"
    try sound.moveYouTube(1)
    try c.expect("Move uses original index despite unique queue", engine.snapshot.trackID == "bbbbbbbbbbb" && sound.preferences.index == 2)
}
