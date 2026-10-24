import Foundation

extension SoundController {
    public func setVolume(_ value: Double) throws {
        let value = value.isFinite ? min(100, max(0, value)) : 0
        try update { $0.volume = value }
        try engine.send(.volume(value))
    }
    public func setPauseSound(_ value: Bool) throws {
        try update { $0.pauseSound = value }
        if !sessionRunning && value { try engine.send(.pause) }
    }
    public func toggle() throws {
        guard preferences.sound != .silent, !sessionReview else { return }
        let paused = engine.snapshot.playing
        if hasActiveSession { try audioControl.setAudioPaused(paused) }
        if paused { try engine.send(.pause) } else { try play() }
        onChange?()
    }
    public func play() throws {
        guard preferences.sound != .silent else { try engine.send(.pause); return }
        if preferences.sound == .youtube {
            let source = pendingSource ?? preferences.youtubeURL
            if !engine.snapshot.connected || engine.snapshot.sourceURL != source { connecting = true
                resumePosition = (preferences.queue.currentID, preferences.index, preferences.time)
                try engine.send(.connect(source)) }
            else {
                if preferences.queue.needsNext { try moveYouTube(1) }
                try engine.send(.play)
            }
        } else {
            let id = preferences.trackID.isEmpty ? engine.tracks.first?.id ?? "" : preferences.trackID
            try engine.send(.loadLocal(preferences.sound, id))
            try engine.send(.play)
        }
    }
    public func seek(_ time: Double) throws {
        guard time.isFinite else { return }
        let value = max(0, min(engine.snapshot.duration, time))
        try engine.send(.seek(value))
        if preferences.sound == .youtube { try update { $0.time = value } }
    }
    public func importFiles(_ urls: [URL]) throws -> SoundImportResult {
        let result = try engine.importFiles(urls)
        if let id = result.imported.last {
            try choose(.music); try selectTrack(id)
        }
        message = result.rejected.joined(separator: "\n")
        onChange?()
        return result
    }
    public func move(_ delta: Int) throws {
        if preferences.sound == .youtube { try moveYouTube(delta); return }
        let tracks = engine.tracks
        guard !tracks.isEmpty else { throw SoundFailure.missingItem }
        let current = tracks.firstIndex(where: { $0.id == preferences.trackID }) ?? 0
        let index = (current + (delta < 0 ? -1 : 1) + tracks.count) % tracks.count
        try selectTrack(tracks[index].id)
    }
}
