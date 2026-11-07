import Foundation
@testable import SoundDomain

@MainActor func test_shouldKeepCurrentVideoOutOfBag_whenShuffleIsEnabled(_ c: Checks) throws {
    let sound = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: SessionControl(), permute: { $0.reversed() })
    sound.preferences.shuffle = false
    sound.preferences.queue.ids = ["a", "b", "c"]
    sound.preferences.queue.currentID = "b"
    try sound.setShuffle(true)
    try c.expect("Enabling shuffle excludes current video", sound.preferences.queue.bag == ["c", "a"] && sound.preferences.queue.cursor == 0)
    sound.preferences.queue.cursor = 1
    try sound.setShuffle(true)
    try c.expect("Repeated setting preserves shuffle position", sound.preferences.queue.cursor == 1)
}
