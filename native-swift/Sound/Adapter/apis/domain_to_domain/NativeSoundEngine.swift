import Foundation
import AVFoundation

@MainActor public final class NativeSoundEngine: NSObject, AdapterEngine, AVAudioPlayerDelegate {
    let directory: URL
    let bundledDirectory: URL?
    let outputMuted: Bool
    var library: LocalLibrary
    var player: AVAudioPlayer?
    var localKind = AdapterKind.white
    var localID = ""
    var volume = 20.0
    var usingYouTube = false
    var localError = ""
    let youtube: any YouTubePlaybackDriver
    public var onChange: (() -> Void)?
    public init(directory: URL, bundledDirectory: URL?, outputMuted: Bool = false,
                youtube: any YouTubePlaybackDriver, deferBundledScan: Bool = false) throws {
        self.directory = directory; self.bundledDirectory = bundledDirectory
        self.outputMuted = outputMuted; self.youtube = youtube
        library = try LocalLibrary(directory: directory, bundledDirectory: bundledDirectory, deferBundledScan: deferBundledScan)
        super.init()
        if !deferBundledScan { localID = library.items.first?.id ?? "" }
        youtube.onChange = { [weak self] in
            guard let self, self.usingYouTube else { return }
            self.onChange?()
        }
    }
    public var tracks: [AdapterTrack] { library.items.map(\.publicValue) }
    public var snapshot: AdapterPlayback {
        if usingYouTube { return youtube.snapshot }
        var result = AdapterPlayback()
        result.playing = player?.isPlaying ?? false
        result.connected = player != nil
        result.currentTime = player?.currentTime ?? 0
        result.duration = player?.duration ?? 0
        if localID.isEmpty, localKind == .music { localID = library.items.first?.id ?? "" }
        result.trackID = localID
        result.title = localKind == .music ? (library.items.first(where: { $0.id == localID })?.title ?? localKind.title) : localKind.title
        result.error = localError
        return result
    }
    public var audioObservation: [String: Any] {
        ["outputMuted": outputMuted, "outputGain": player?.volume ?? 0,
         "numberOfLoops": player?.numberOfLoops ?? 0, "playing": player?.isPlaying ?? false]
    }
    public func send(_ command: AdapterCommand) throws {
        do {
            try execute(command)
            localError = ""
        } catch {
            localError = error.localizedDescription
            onChange?()
            throw error
        }
        onChange?()
    }
    func execute(_ command: AdapterCommand) throws {
        switch command {
        case .cancelConnection: youtube.cancelConnection()
        case .connect(let url):
            player?.pause(); usingYouTube = true
            try youtube.connect(url)
        case .loadLocal(let kind, let id):
            let playing = !usingYouTube && (player?.isPlaying ?? false)
            try loadLocal(kind, id: id, playing: playing)
            usingYouTube = false; youtube.cancelConnection(); youtube.pause()
        case .volume(let value):
            volume = value.isFinite ? min(100, max(0, value)) : 0
            player?.volume = outputMuted ? 0 : Float(volume / 100)
            try youtube.volume(outputMuted ? 0 : volume)
        case .play:
            if usingYouTube { try youtube.play() }
            else if player?.play() != true { throw AdapterFailure.unavailable("No se pudo iniciar la reproducción.") }
        case .pause:
            if usingYouTube { youtube.pause() } else { player?.pause() }
        case .stop:
            if usingYouTube { youtube.pause() }
            else { player?.stop(); player?.currentTime = 0 }
        case .seek(let time):
            if usingYouTube { try youtube.seek(time) } else { player?.currentTime = time }
        case .video(let id, let index): try youtube.select(id: id, index: index)
        }
    }
}
