extension SoundController {
    func moveYouTube(_ delta: Int) throws {
        var queue = preferences.queue
        let videoID = delta < 0 ? queue.previous(shuffle: preferences.shuffle) :
            queue.next(shuffle: preferences.shuffle, permute: permute)
        guard let videoID, let playlistIndex = engine.snapshot.playlist.firstIndex(of: videoID) else { return }
        try engine.send(.video(videoID, playlistIndex))
        queue.played(videoID)
        try update {
            $0.queue = queue
            $0.index = playlistIndex
            $0.time = 0
        }
    }
}
