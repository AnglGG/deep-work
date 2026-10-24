import Foundation
import SoundDomain
import SoundAdapter

final class SessionControl: SoundSessionControl {
    var paused = false
    func setAudioPaused(_ value: Bool) throws { paused = value }
}
@MainActor final class OfflineYouTube: YouTubePlaybackDriver {
    var snapshot = AdapterPlayback()
    var onChange: (() -> Void)?
    func connect(_ url: String) throws {
        snapshot.sourceURL = url; snapshot.connected = true; snapshot.duration = 240
        snapshot.playlist = ["aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"]
        snapshot.trackID = snapshot.playlist[0]; onChange?()
    }
    func play() throws { snapshot.playing = true; onChange?() }
    func pause() { snapshot.playing = false; onChange?() }
    func volume(_ value: Double) throws {}
    func seek(_ time: Double) throws { snapshot.currentTime = time; onChange?() }
    func select(id: String, index: Int) throws { snapshot.trackID = id; onChange?() }
}
func wave() -> Data {
    let samples = 48000 * 2
    var data = Data()
    func text(_ value: String) { data.append(contentsOf: value.utf8) }
    func u16(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
    func u32(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
    text("RIFF"); u32(UInt32(36 + samples * 2)); text("WAVEfmt "); u32(16)
    u16(1); u16(1); u32(48000); u32(96000); u16(2); u16(16); text("data"); u32(UInt32(samples * 2))
    for _ in 0..<samples { u16(0) }
    return data
}
