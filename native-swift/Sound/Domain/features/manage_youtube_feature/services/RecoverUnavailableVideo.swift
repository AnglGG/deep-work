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
}
