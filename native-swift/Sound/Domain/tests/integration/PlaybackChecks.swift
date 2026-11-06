import Foundation
import SoundDomain

@MainActor func playbackChecks(_ sound: SoundController, _ storage: MemorySettings, _ engine: Player,
                              _ session: SessionControl, _ c: Checks) throws {
    sound.setSession(id: "paused-fixture", running: false, review: false)
    try sound.choose(.music); try sound.selectTrack("one"); try sound.toggle()
    try c.expect("Local selection and play use engine", sound.snapshot.playback.playing && sound.snapshot.trackID == "one")
    try sound.toggle()
    try c.expect("Toggle requests session audioPaused", session.paused && !engine.snapshot.playing)
    try sound.handle(.play); try sound.setPauseSound(false); try sound.handle(.pause)
    try c.expect("Keep sound on session pause", engine.snapshot.playing)
    try sound.setPauseSound(true)
    try c.expect("Pause setting stops audio while paused", !engine.snapshot.playing)
    try sound.setVolume(999)
    try c.expect("Volume clamps", sound.snapshot.volume == 100)
    try sound.seek(90)
    try c.expect("Seek reaches actual engine", engine.snapshot.currentTime == 90)
    try sound.choose(.youtube); try sound.selectSource("list:PLabcdefghij")
    sound.setSession(id: "session", running: true, review: false)
    try sound.handle(.play); sound.refresh()
    engine.snapshot.currentTime = 10; sound.refresh()
    let writesAtCheckpoint = storage.writes
    engine.snapshot.currentTime = 11; sound.refresh()
    engine.snapshot.currentTime = 12; sound.refresh()
    try c.expect("Playback progress does not write for every update", storage.writes == writesAtCheckpoint)
    engine.snapshot.currentTime = 15; sound.refresh()
    try c.expect("Playback progress checkpoints periodically", storage.writes == writesAtCheckpoint + 1 && storage.values["youtubeTime"] == .number(15))
    engine.snapshot.currentTime = 16; engine.snapshot.playing = false; sound.refresh()
    try c.expect("Pause saves the latest playback position", storage.writes == writesAtCheckpoint + 2 && storage.values["youtubeTime"] == .number(16))
    engine.snapshot.playing = true
    var visited: [String] = []
    for _ in 0..<3 { try sound.move(1); visited.append(engine.snapshot.trackID) }
    try c.expect("Shuffle visits one permutation without losing IDs", Set(visited).count == 3)
    let queue = storage.values["youtubeShuffle"]
    try sound.rename("list:PLabcdefghij", title: "Mi lista")
    try c.expect("Rename retains persisted shuffle queue", queue == storage.values["youtubeShuffle"])
    try sound.setShuffle(false); engine.snapshot.trackID = "aaaaaaaaaaa"; sound.refresh(); try sound.move(1)
    try c.expect("Ordered next", engine.snapshot.trackID == "bbbbbbbbbbb")
    try sound.move(-1)
    try c.expect("Ordered previous", engine.snapshot.trackID == "aaaaaaaaaaa")
    let url = sound.snapshot.youtubeURL
    engine.fails = true
    do { try sound.selectSource("video:bbbbbbbbbbb"); try c.expect("Failed selection throws", false) } catch {}
    try c.expect("Failed selection preserves confirmed URL", sound.snapshot.youtubeURL == url)
    engine.fails = false
    try sound.handle(.finish); try sound.toggle()
    try c.expect("Review cannot restart audio", !engine.snapshot.playing)
    try sound.handle(.prepare); try sound.choose(.silent); try sound.play()
    try c.expect("Silence never plays", !engine.snapshot.playing)
    let idleOwner = SessionControl(); idleOwner.rejects = true
    let idle = try SoundController(storage: MemorySettings(), engine: Player(), audioControl: idleOwner)
    try idle.choose(.music); try idle.toggle()
    try c.expect("Idle listening needs no active session mutation", idle.snapshot.playback.playing)
}
