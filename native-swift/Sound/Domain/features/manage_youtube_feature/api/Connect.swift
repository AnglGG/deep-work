import Foundation

extension SoundController {
    public func connect() throws {
        connecting = sessionRunning
        resumePosition = (preferences.queue.currentID, preferences.index, preferences.time)
        try engine.send(.connect(preferences.youtubeURL))
    }
}
