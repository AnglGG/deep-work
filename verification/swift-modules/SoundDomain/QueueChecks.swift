import Foundation
import SoundDomain

@MainActor func queueChecks(_ c: Checks) throws {
    let storage = MemorySettings(), engine = Player()
    let sound = try SoundController(storage: storage, engine: engine, audioControl: SessionControl(), permute: { $0 })
    try sound.choose(.youtube); try sound.connect(); try sound.setShuffle(false)
    engine.snapshot.trackID = "aaaaaaaaaaa"; sound.refresh()
    engine.snapshot.playlist = ["ccccccccccc", "aaaaaaaaaaa", "bbbbbbbbbbb"]
    engine.snapshot.trackID = "ccccccccccc"; sound.refresh()
    try c.expect("Playlist reordering preserves current video by ID", engine.snapshot.trackID == "aaaaaaaaaaa")
    engine.snapshot.playlist = ["ccccccccccc", "bbbbbbbbbbb"]; sound.refresh()
    try c.expect("Removed current video advances to remaining ID", ["ccccccccccc", "bbbbbbbbbbb"].contains(engine.snapshot.trackID))
    try sound.setShuffle(true)
    engine.snapshot.errorCode = 100; engine.snapshot.error = "Unavailable"; sound.refresh()
    try c.expect("Unavailable video skips through native queue", engine.snapshot.errorCode == 0)
    engine.snapshot.errorCode = 100; engine.snapshot.error = "Unavailable"; sound.refresh()
    try c.expect("Exhausted unavailable playlist stops with explanation", !engine.snapshot.playing && sound.snapshot.message == "No hay vídeos disponibles en esta lista.")
    let legacy = MemorySettings()
    legacy.values.merge(["sound": .string("youtube"), "youtubeIndex": .integer(1), "youtubeTime": .number(37)]) { _, new in new }
    let resumedPlayer = Player()
    let resumed = try SoundController(storage: legacy, engine: resumedPlayer, audioControl: SessionControl())
    try resumed.play()
    try c.expect("Legacy position without shuffle metadata restores", resumedPlayer.snapshot.trackID == "bbbbbbbbbbb" && resumedPlayer.snapshot.currentTime == 37)
    try resumed.add("https://youtube.com/playlist?list=PLabcdefghij")
    try resumed.selectSource("list:PLabcdefghij")
    try c.expect("Confirmed source switch retains playback intent", resumedPlayer.snapshot.playing)
    try resumed.setShuffle(false)
    resumed.setSession(id: "ordered-session", running: true, review: false)
    try resumed.play()
    let orderedID = resumedPlayer.snapshot.trackID
    try resumedPlayer.send(.pause); try resumed.play()
    try c.expect("Ordered session resume retains its video", resumedPlayer.snapshot.trackID == orderedID)
    var clock = 0.0
    let undo = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: SessionControl(), now: { clock })
    try undo.add("https://youtu.be/aaaaaaaaaaa"); try undo.remove("video:aaaaaaaaaaa")
    clock = 9
    try c.expect("Undo expires after eight seconds", !undo.snapshot.canUndo)
    try undo.undoRemove()
    try c.expect("Expired undo cannot restore", undo.snapshot.library.isEmpty)
}
