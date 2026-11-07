import Foundation
@testable import SoundDomain

@MainActor func test_shouldPreserveTitle_whenRenameIsInvalid(_ c: Checks) throws {
    let sound = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: SessionControl())
    try sound.add("https://youtu.be/aaaaaaaaaaa")
    try sound.rename("video:aaaaaaaaaaa", title: "  Título  ")
    var rejected = false
    do { try sound.rename("video:aaaaaaaaaaa", title: " ") }
    catch SoundFailure.invalidTitle { rejected = true }
    try c.expect("Invalid rename preserves confirmed title", rejected && sound.snapshot.library[0].title == "Título")
    try c.expect("Manual title stays marked", sound.snapshot.library[0].renamed)
}
