import Foundation
@testable import SoundDomain

@MainActor func test_shouldImportDistinctSources_whenInputContainsDuplicatesAndInvalidLinks(_ c: Checks) throws {
    let sound = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: SessionControl())
    let message = try sound.add("https://youtu.be/aaaaaaaaaaa https://youtu.be/aaaaaaaaaaa invalid")
    try c.expect("Import reports each category", message == "1 añadida · 1 ya guardada · 1 no reconocida")
    try c.expect("Import preserves one canonical source", sound.snapshot.library.map(\.id) == ["video:aaaaaaaaaaa"])
    let emptyMessage = try sound.add(" ")
    try c.expect("Empty import has actionable feedback", emptyMessage == "Pega un enlace de YouTube.")
}
