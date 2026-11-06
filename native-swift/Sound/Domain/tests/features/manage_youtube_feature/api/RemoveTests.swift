import Foundation
@testable import SoundDomain

@MainActor func test_shouldRetainLibrary_whenRemovalCannotPersist(_ c: Checks) throws {
    let storage = MemorySettings()
    let sound = try SoundController(storage: storage, engine: Player(), audioControl: SessionControl())
    try sound.add("https://youtu.be/aaaaaaaaaaa")
    storage.fails = true
    var failed = false
    do { try sound.remove("video:aaaaaaaaaaa") } catch { failed = true }
    try c.expect("Failed deletion is reported without offering undo", failed && sound.snapshot.library.count == 1 && !sound.snapshot.canUndo)
}
