import Foundation

extension SoundController {
    func recoverUnavailableVideo(_ status: SoundPlayback) throws -> Bool {
        guard preferences.sound == .youtube, [100, 101, 150, 2, 5].contains(status.errorCode) else { return false }
        guard !status.trackID.isEmpty, !unavailableIDs.contains(status.trackID) else { return true }
        unavailableIDs.insert(status.trackID)
        if unavailableIDs.count < preferences.queue.ids.count {
            try moveYouTube(1)
        } else {
            connecting = false
            try engine.send(.pause)
            message = "No hay vídeos disponibles en esta lista."
        }
        return true
    }
    func reconcileChangedPlaylist(_ status: SoundPlayback) throws -> Bool {
        guard !connecting, !preferences.queue.ids.isEmpty,
              preferences.queue.ids != PlaybackQueue.uniqueIDs(status.playlist) else { return false }
        let id = preferences.queue.currentID
        try update { $0.queue.reconcile(status.playlist, permute: permute) }
        if let index = status.playlist.firstIndex(of: id) {
            if status.trackID != id { try engine.send(.video(id, index)) }
            try update { $0.index = index }
        } else { try moveYouTube(1) }
        return true
    }
}
