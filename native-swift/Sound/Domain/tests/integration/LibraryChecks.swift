import Foundation
import SoundDomain

@MainActor func libraryChecks(_ sound: SoundController, _ storage: MemorySettings, _ engine: Player, _ c: Checks) throws {
    for url in ["http://youtu.be/aaaaaaaaaaa", "https://evil.com/watch?v=aaaaaaaaaaa", "https://youtube.com/watch?v=x",
                "https://user@youtube.com/watch?v=aaaaaaaaaaa", "https://youtu.be/aaaaaaaaaaa?list=x"] {
        try c.expect("Reject invalid source " + url, YouTubeSource.parse(url) == nil)
    }
    try c.expect("Music hostname and playlist canonicalize", YouTubeSource.parse("https://music.youtube.com/watch?v=x&list=PLabcdefghij")?.id == "list:PLabcdefghij")
    try sound.add("https://youtu.be/aaaaaaaaaaa https://www.youtube.com/playlist?list=PLabcdefghij rubbish")
    try c.expect("Add video/list with invalid feedback", sound.snapshot.library.count == 2 && sound.snapshot.message.contains("1 no reconocida"))
    let first = sound.snapshot.library[0].id
    try sound.add("https://youtube.com/shorts/aaaaaaaaaaa")
    try c.expect("Canonical duplicates retain ID", sound.snapshot.library.count == 2 && sound.snapshot.message.contains("ya guardada"))
    try sound.rename(first, title: "  Mi canción  ")
    try c.expect("Rename trims and keeps ID", sound.snapshot.library[0].title == "Mi canción" && sound.snapshot.library[0].id == first)
    do { try sound.rename(first, title: "  "); try c.expect("Empty title rejected", false) } catch SoundFailure.invalidTitle {}
    try sound.remove(first)
    try sound.add("https://youtu.be/bbbbbbbbbbb")
    try sound.undoRemove()
    try c.expect("Undo merges with later additions at original position", sound.snapshot.library.count == 3 && sound.snapshot.library[0].id == first)
    let saved = sound.snapshot.library
    storage.fails = true
    do { try sound.remove(first); try c.expect("Write failure thrown", false) } catch {}
    try c.expect("Failed write retains library", sound.snapshot.library == saved)
    storage.fails = false
    let restored = try SoundController(storage: storage, engine: Player(), audioControl: SessionControl())
    try c.expect("Settings restore renamed library", restored.snapshot.library == sound.snapshot.library)
    let empty = MemorySettings(); empty.values["youtubeURL"] = .string("https://youtu.be/aaaaaaaaaaa")
    let e = try SoundController(storage: empty, engine: Player(), audioControl: SessionControl())
    try c.expect("Explicit empty library remains empty", e.snapshot.library.isEmpty)
    empty.values.removeValue(forKey: "youtubeLibrary")
    let legacy = try SoundController(storage: empty, engine: Player(), audioControl: SessionControl())
    try c.expect("Absent library migrates legacy URL", legacy.snapshot.library.first?.id == first)
}
