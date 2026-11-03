import Foundation
import SoundDomain

@MainActor final class IndexedPlaylistPlayer: SoundEngine {
    let base = Player()
    var delaysSelection = false
    var pendingIndex: Int?
    var selectionRequests = 0
    var snapshot: SoundPlayback { get { base.snapshot } set { base.snapshot = newValue } }
    var tracks: [SoundTrack] { base.tracks }
    var onChange: (() -> Void)? { get { base.onChange } set { base.onChange = newValue } }
    func importFiles(_ urls: [URL]) throws -> SoundImportResult { try base.importFiles(urls) }
    func send(_ command: SoundEngineCommand) throws {
        switch command {
        case .connect(let url):
            snapshot.sourceURL = url; snapshot.connected = true
            snapshot.playlist = ["aaaaaaaaaaa", "aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"]
            onChange?()
        case .video(_, let index):
            guard snapshot.playlist.indices.contains(index) else { throw SoundFailure.unavailable("Invalid playlist index") }
            selectionRequests += 1
            if delaysSelection {
                pendingIndex = index; snapshot.trackID = ""; snapshot.playing = false
                snapshot.currentTime = 0; onChange?(); return
            }
            try base.send(.video(snapshot.playlist[index], index))
        case .play where pendingIndex != nil: onChange?()
        default: try base.send(command)
        }
    }
    func finishBuffering() {
        guard let index = pendingIndex else { return }
        pendingIndex = nil; snapshot.trackID = snapshot.playlist[index]
        snapshot.playing = true; snapshot.currentTime = 1; onChange?()
    }
}

@MainActor func duplicatePlaylistChecks(_ c: Checks) throws {
    try bufferingPlaylistChecks(c)
    let storage = MemorySettings(), player = IndexedPlaylistPlayer()
    let sound = try SoundController(storage: storage, engine: player, audioControl: SessionControl(), permute: { $0 })
    try sound.choose(.youtube); try sound.setShuffle(false); try sound.play()
    sound.refresh() // Settle the first playing acknowledgement before measuring unchanged updates.
    let initialWrites = storage.writes
    for time in 1...4 { player.snapshot.currentTime = Double(time); sound.refresh() }
    let stableWrites = storage.writes == initialWrites
    player.snapshot.currentTime = 6; sound.refresh()
    let savedProgress = storage.values["youtubeTime"] == .number(6)
    try sound.move(1)
    let nextVideo = player.snapshot.trackID
    try c.expect("Next skips duplicate using the original YouTube index", nextVideo == "bbbbbbbbbbb")
    try c.expect("Unchanged duplicate playlist does not trigger repeated saves", stableWrites)
    try c.expect("Duplicate playlist still checkpoints progress", savedProgress)
    try sound.move(-1)
    try c.expect("Previous resolves its original YouTube index", player.snapshot.trackID == "aaaaaaaaaaa")
    player.snapshot.ended = true; player.snapshot.playing = false; sound.refresh()
    try c.expect("Ended duplicate playlist advances instead of reconciling forever", player.snapshot.trackID == "bbbbbbbbbbb")
    player.snapshot.playlist = ["ccccccccccc", "bbbbbbbbbbb", "bbbbbbbbbbb", "aaaaaaaaaaa"]
    sound.refresh(); try sound.move(1)
    try c.expect("Real playlist reordering is still applied", player.snapshot.trackID == "aaaaaaaaaaa")
    let shuffledPlayer = IndexedPlaylistPlayer()
    let shuffled = try SoundController(storage: MemorySettings(), engine: shuffledPlayer,
        audioControl: SessionControl(), permute: { $0.reversed() })
    try shuffled.choose(.youtube)
    shuffled.setSession(id: "duplicate-shuffle", running: true, review: false)
    try shuffled.handle(.play)
    try c.expect("Session starts shuffled track at its original index", shuffledPlayer.snapshot.playing && shuffledPlayer.snapshot.trackID == "ccccccccccc")
    shuffledPlayer.snapshot.errorCode = 100; shuffledPlayer.snapshot.error = "Unavailable"
    shuffled.refresh()
    try c.expect("Unavailable shuffled track skips to a distinct playable position", shuffledPlayer.snapshot.trackID == "bbbbbbbbbbb" && shuffledPlayer.snapshot.errorCode == 0)
}

@MainActor func bufferingPlaylistChecks(_ c: Checks) throws {
    let player = IndexedPlaylistPlayer(); player.delaysSelection = true
    let sound = try SoundController(storage: MemorySettings(), engine: player,
        audioControl: SessionControl(), permute: { $0.reversed() })
    try sound.choose(.youtube)
    sound.setSession(id: "buffering-shuffle", running: true, review: false)
    try sound.handle(.play)
    // The real IFrame reports an empty video ID while a shuffled selection buffers.
    // Reissuing playVideoAt on these callbacks restarts buffering indefinitely.
    for _ in 0..<8 { player.onChange?() }
    try c.expect("Buffering a duplicate playlist never restarts the selected video", player.selectionRequests == 1)
    try sound.toggle()
    try c.expect("Retrying Play while buffering keeps the pending selection", player.selectionRequests == 1)
    player.finishBuffering()
    try c.expect("Shuffled duplicate playlist starts after buffering", sound.snapshot.playback.playing
        && sound.snapshot.playback.trackID == "ccccccccccc" && sound.snapshot.playback.currentTime == 1)
}
