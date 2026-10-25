import Foundation

extension SoundController {
    func localTrackID(_ value: SoundPreferences) -> String {
        value.trackID.isEmpty ? engine.tracks.first?.id ?? "" : value.trackID
    }
    public func choose(_ sound: SoundKind) throws {
        guard sound != preferences.sound else { return }
        let previous = preferences, wasPlaying = engine.snapshot.playing
        processing = true
        defer { processing = false; onChange?() }
        do {
            switch sound {
            case .music:
                let id = localTrackID(preferences)
                // Empty libraries can be selected; playback then explains how to add files.
                if !id.isEmpty { try engine.send(.loadLocal(sound, id)) }
                else { try engine.send(.pause) }
            case .white, .pink, .brown: try engine.send(.loadLocal(sound, ""))
            case .silent, .youtube: try engine.send(.pause)
            }
            try update { $0.sound = sound }
            connecting = false
            if hasActiveSession { try audioControl.setAudioPaused(false) }
            if wasPlaying || sessionRunning { try play() }
        } catch {
            try restoreSelection(previous, playing: wasPlaying)
            throw error
        }
    }
    public func selectTrack(_ id: String) throws {
        guard engine.tracks.contains(where: { $0.id == id }) else { throw SoundFailure.missingItem }
        let previous = preferences, playing = engine.snapshot.playing
        processing = true
        defer { processing = false; onChange?() }
        do {
            try engine.send(.loadLocal(.music, id))
            try update { $0.trackID = id }
        } catch {
            try restoreSelection(previous, playing: playing)
            throw error
        }
    }
    func restoreSelection(_ previous: SoundPreferences, playing: Bool) throws {
        if preferences.sound != previous.sound || preferences.trackID != previous.trackID {
            try storage.apply(previous.patch()); preferences = previous
        }
        switch previous.sound {
        case .youtube: try engine.send(.connect(previous.youtubeURL))
        case .silent: try engine.send(.pause)
        default:
            let id = localTrackID(previous)
            try engine.send(.loadLocal(previous.sound, id))
        }
        if playing { try engine.send(.play) } else { try engine.send(.pause) }
    }
}
