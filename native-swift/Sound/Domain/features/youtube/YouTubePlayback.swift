import Foundation

extension SoundController {
    func moveYouTube(_ delta: Int) throws {
        var queue = preferences.queue
        let id = delta < 0 ? queue.previous(shuffle: preferences.shuffle) :
            queue.next(shuffle: preferences.shuffle, permute: permute)
        guard let id, let index = engine.snapshot.playlist.firstIndex(of: id) else { return }
        try engine.send(.video(id, index))
        queue.played(id)
        try update { $0.queue = queue; $0.index = index; $0.time = 0 }
    }
    public func cancelConnection() throws {
        pendingSource = nil; connecting = false; resumePosition = nil
        try engine.send(.cancelConnection)
        onChange?()
    }
    public func connect() throws {
        connecting = sessionRunning
        resumePosition = (preferences.queue.currentID, preferences.index, preferences.time)
        try engine.send(.connect(preferences.youtubeURL))
    }
    public func refresh() { receivePlayback() }
    func receivePlayback() {
        guard !processing else { return }
        processing = true
        defer { processing = false; onChange?() }
        let status = engine.snapshot
        do {
            if try recoverUnavailableVideo(status) { return }
            if preferences.sound == .music, !status.trackID.isEmpty,
               preferences.trackID != status.trackID, engine.tracks.contains(where: { $0.id == status.trackID }) {
                try update { $0.trackID = status.trackID }
            }
            if preferences.sound == .youtube, status.connected, !status.loading, !status.playlist.isEmpty, status.error.isEmpty {
                if let source = pendingSource, status.sourceURL == source {
                    try update { next in
                        if next.youtubeURL != source {
                            next.youtubeURL = source; next.queue = PlaybackQueue(); next.queue.needsNext = true;
                            next.queue.playlistID = YouTubeSource.parse(source)?.id.replacingOccurrences(of: "list:", with: "") ?? ""; next.time = 0; next.index = 0
                        }
                    }
                    pendingSource = nil; unavailableIDs = []
                }
                if try reconcileChangedPlaylist(status) { return }
                var next = preferences
                next.queue.reconcile(status.playlist, permute: permute)
                if !connecting && !status.trackID.isEmpty { next.queue.currentID = status.trackID }
                if !connecting && status.playing { next.queue.played(status.trackID) }
                if !connecting {
                    let time = max(0, status.currentTime)
                    // Persist progress in bounded checkpoints; pauses and track changes flush immediately.
                    if !status.playing || status.trackID != preferences.queue.currentID || abs(time - preferences.time) >= 5 {
                        next.time = time
                    }
                }
                if !connecting, let index = status.playlist.firstIndex(of: status.trackID) { next.index = index }
                if let index = next.library.firstIndex(where: { $0.url == next.youtubeURL }),
                   !next.library[index].renamed {
                    let title = next.library[index].type == "video" ? status.title : status.playlistTitle
                    if !title.isEmpty { next.library[index].title = String(title.prefix(500)) }
                }
                if next != preferences {
                    let patch = try next.patch()
                    if patch.values != (try preferences.patch()).values { try storage.apply(patch) }
                }
                preferences = next
                if connecting {
                    connecting = false
                    if preferences.queue.needsNext, preferences.shuffle { try moveYouTube(1) }
                    else if let (savedID, index, time) = resumePosition {
                        let index = min(max(0, index), status.playlist.count - 1)
                        let id = status.playlist.contains(savedID) ? savedID : status.playlist[index]
                        try engine.send(.video(id, status.playlist.firstIndex(of: id) ?? index))
                        try engine.send(.seek(time))
                    }
                    resumePosition = nil
                    try engine.send(.play)
                }
                if status.ended && !endedHandled { endedHandled = true; try moveYouTube(1) }
                if !status.ended { endedHandled = false }
            }
            if !status.error.isEmpty { connecting = false; pendingSource = nil; message = status.error }
        } catch {
            message = error.localizedDescription
            if pendingSource != nil {
                pendingSource = nil; connecting = false
                do { try engine.send(.connect(preferences.youtubeURL)) }
                catch { message += " · " + error.localizedDescription }
            }
        }
    }
}
