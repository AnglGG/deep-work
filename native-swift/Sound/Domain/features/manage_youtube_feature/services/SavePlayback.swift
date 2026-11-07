extension SoundController {
    func savePlayback(_ status: SoundPlayback) throws {
        var next = preferences
        next.queue.reconcile(status.playlist, permute: permute)
        if !connecting {
            if !status.trackID.isEmpty { next.queue.currentID = status.trackID }
            if status.playing { next.queue.played(status.trackID) }
            let time = max(0, status.currentTime)
            // Pauses and track changes flush immediately; playback uses bounded checkpoints.
            if !status.playing || status.trackID != preferences.queue.currentID || abs(time - preferences.time) >= 5 {
                next.time = time
            }
            if let playlistIndex = status.playlist.firstIndex(of: status.trackID) { next.index = playlistIndex }
        }
        if let libraryIndex = next.library.firstIndex(where: { $0.url == next.youtubeURL }),
           !next.library[libraryIndex].renamed {
            let title = next.library[libraryIndex].type == "video" ? status.title : status.playlistTitle
            if !title.isEmpty { next.library[libraryIndex].title = String(title.prefix(500)) }
        }
        if next != preferences {
            let patch = try next.patch()
            if patch.values != (try preferences.patch()).values { try storage.apply(patch) }
        }
        preferences = next
    }
}
