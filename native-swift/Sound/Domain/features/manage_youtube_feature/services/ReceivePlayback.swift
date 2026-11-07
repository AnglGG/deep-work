import Foundation

extension SoundController {
    func receivePlayback() {
        guard !processing else { return }
        processing = true
        defer {
            processing = false
            onChange?()
        }
        let status = engine.snapshot
        do {
            if try recoverUnavailableVideo(status) { return }
            try synchronizeLocalTrack(status)
            if preferences.sound == .youtube, status.connected, !status.loading,
               !status.playlist.isEmpty, status.error.isEmpty {
                try confirmSource(status)
                if try reconcileChangedPlaylist(status) { return }
                try savePlayback(status)
                try resumeConnection(status)
                try advanceEndedPlayback(status)
            }
            if !status.error.isEmpty {
                connecting = false
                pendingSource = nil
                message = status.error
            }
        } catch {
            restoreConfirmedSource(after: error)
        }
    }

    private func synchronizeLocalTrack(_ status: SoundPlayback) throws {
        guard preferences.sound == .music, !status.trackID.isEmpty,
              preferences.trackID != status.trackID,
              engine.tracks.contains(where: { $0.id == status.trackID }) else { return }
        try update { $0.trackID = status.trackID }
    }

    private func advanceEndedPlayback(_ status: SoundPlayback) throws {
        if status.ended && !endedHandled {
            endedHandled = true
            try moveYouTube(1)
        }
        if !status.ended { endedHandled = false }
    }

    private func restoreConfirmedSource(after error: Error) {
        message = error.localizedDescription
        guard pendingSource != nil else { return }
        pendingSource = nil
        connecting = false
        do { try engine.send(.connect(preferences.youtubeURL)) }
        catch { message += " · " + error.localizedDescription }
    }
}
