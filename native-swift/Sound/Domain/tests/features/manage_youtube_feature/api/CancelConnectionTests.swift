import Foundation
@testable import SoundDomain

@MainActor func test_shouldClearPendingIntent_whenConnectionIsCancelled(_ c: Checks) throws {
    let sound = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: SessionControl())
    sound.connecting = true
    sound.pendingSource = "pending"
    sound.resumePosition = ("video", 1, 20)
    try sound.cancelConnection()
    try c.expect("Cancellation clears pending and resume state", !sound.connecting && sound.pendingSource == nil && sound.resumePosition == nil)
}
