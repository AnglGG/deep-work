import Foundation

public struct ShellSoundChoice: Equatable {
    public let id: String
    public let title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}
// Sound owns playback and preferences; shell only displays and emits intentions.
public struct ShellSoundPresentation: Equatable {
    public var source: String
    public var title: String
    public var playing: Bool
    public var failed: Bool
    public var volume: Int
    public var tracks: [ShellSoundChoice]
    public init(source: String = "white", title: String = "Ruido blanco", playing: Bool = false,
                failed: Bool = false, volume: Int = 20, tracks: [ShellSoundChoice] = []) {
        self.source = source; self.title = title; self.playing = playing
        self.failed = failed; self.volume = max(0, min(100, volume)); self.tracks = tracks
    }
}
public protocol ShellSoundSurface: ShellStatusSurface { func updateSound(_ value: ShellSoundPresentation) }
public protocol ShellNotchPreferences: AnyObject {
    var notchEnabled: Bool { get set }
}
