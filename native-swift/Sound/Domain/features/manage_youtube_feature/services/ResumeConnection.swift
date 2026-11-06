extension SoundController {
    func resumeConnection(_ status: SoundPlayback) throws {
        guard connecting else { return }
        connecting = false
        if preferences.queue.needsNext, preferences.shuffle {
            try moveYouTube(1)
        } else if let (savedVideoID, savedIndex, time) = resumePosition {
            let playlistIndex = min(max(0, savedIndex), status.playlist.count - 1)
            let videoID = status.playlist.contains(savedVideoID) ? savedVideoID : status.playlist[playlistIndex]
            try engine.send(.video(videoID, status.playlist.firstIndex(of: videoID) ?? playlistIndex))
            try engine.send(.seek(time))
        }
        resumePosition = nil
        try engine.send(.play)
    }
}
