import Foundation

extension SoundController {
    public func selectSource(_ sourceID: String) throws {
        guard let item = preferences.library.first(where: { $0.id == sourceID }) else { throw SoundFailure.missingItem }
        connecting = engine.snapshot.playing || connecting
        resumePosition = nil
        pendingSource = item.url
        do { try engine.send(.connect(item.url)) }
        catch {
            pendingSource = nil
            throw error
        }
        receivePlayback()
        onChange?()
    }
}
