import Foundation
@testable import SoundDomain

@MainActor func test_shouldRetainPendingSelection_whenSourcePersistenceFails(_ c: Checks) throws {
    let storage = MemorySettings()
    let sound = try SoundController(storage: storage, engine: Player(), audioControl: SessionControl())
    sound.pendingSource = "https://www.youtube.com/playlist?list=PLabcdefghij"
    var status = SoundPlayback()
    status.sourceURL = sound.pendingSource!
    let confirmed = sound.snapshot.youtubeURL
    storage.fails = true
    var failed = false
    do { try sound.confirmSource(status) } catch { failed = true }
    try c.expect("Confirmation commits only after storage", failed && sound.pendingSource != nil && sound.snapshot.youtubeURL == confirmed)
    storage.fails = false
    try sound.confirmSource(status)
    try c.expect("Successful confirmation resets queue", sound.pendingSource == nil && sound.preferences.queue.needsNext && sound.preferences.queue.playlistID == "PLabcdefghij")
}
