import Foundation

extension SoundController {
    /// Window close/sleep always pauses, independently of the pause-sound preference.
    public func forcePause() throws {
        try engine.send(.pause)
        sessionRunning = false
        connecting = false
        onChange?()
    }
}
