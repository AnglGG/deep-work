import Foundation

extension SoundController {
    public func cancelConnection() throws {
        pendingSource = nil
        connecting = false
        resumePosition = nil
        try engine.send(.cancelConnection)
        onChange?()
    }
}
