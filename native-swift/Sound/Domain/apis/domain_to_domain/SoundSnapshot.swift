import Foundation

public struct SoundSnapshot: Sendable {
    public let sound: SoundKind
    public let volume: Double
    public let pauseSound: Bool
    public let trackID: String
    public let youtubeURL: String
    public let library: [YouTubeSource]
    public let shuffle: Bool
    public let tracks: [SoundTrack]
    public let playback: SoundPlayback
    public let message: String
    public let canUndo: Bool
}
