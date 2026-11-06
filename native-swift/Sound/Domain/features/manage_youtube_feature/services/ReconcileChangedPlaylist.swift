import Foundation

extension SoundController {
    func reconcileChangedPlaylist(_ status: SoundPlayback) throws -> Bool {
        guard !connecting, !preferences.queue.ids.isEmpty,
              preferences.queue.ids != PlaybackQueue.uniqueIDs(status.playlist) else { return false }
        let videoID = preferences.queue.currentID
        try update { $0.queue.reconcile(status.playlist, permute: permute) }
        if let playlistIndex = status.playlist.firstIndex(of: videoID) {
            if status.trackID != videoID { try engine.send(.video(videoID, playlistIndex)) }
            try update { $0.index = playlistIndex }
        } else { try moveYouTube(1) }
        return true
    }
}
