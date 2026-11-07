import Foundation
@testable import SoundDomain

@MainActor func test_shouldMergeUndo_whenLibraryHasLaterAdditions(_ c: Checks) throws {
    var clock = 0.0
    let sound = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: SessionControl(), now: { clock })
    try sound.add("https://youtu.be/aaaaaaaaaaa")
    try sound.remove("video:aaaaaaaaaaa")
    try sound.add("https://youtu.be/bbbbbbbbbbb")
    try sound.undoRemove()
    try c.expect("Undo restores original position beside later additions", sound.snapshot.library.map(\.id) == ["video:aaaaaaaaaaa", "video:bbbbbbbbbbb"])
    try sound.remove("video:aaaaaaaaaaa")
    clock = 8
    try sound.undoRemove()
    try c.expect("Undo expires at the boundary", sound.snapshot.library.map(\.id) == ["video:bbbbbbbbbbb"] && !sound.snapshot.canUndo)
}
