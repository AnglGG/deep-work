import Foundation

/// Owns provider selection. Engines never know the web host or each other.
@MainActor
final class PlaybackCoordinator {
    private let audio: LocalAudioController
    private let youtube: YouTubeAudioController
    private var usingYouTube = false
    var onChange: (() -> Void)?

    init(audio: LocalAudioController, youtube: YouTubeAudioController) {
        self.audio = audio
        self.youtube = youtube
        audio.onChange = { [weak self] _ in
            guard let self, !self.usingYouTube else { return }
            self.onChange?()
        }
        youtube.onChange = { [weak self] _ in
            guard let self, self.usingYouTube else { return }
            self.onChange?()
        }
    }

    var snapshot: [String: Any] { usingYouTube ? youtube.snapshot : audio.snapshot }
    var localSnapshot: [String: Any] { audio.snapshot }

    func handle(_ request: AudioRequest) {
        if request.sound == "youtube" {
            if !usingYouTube { audio.handle(AudioRequest(action: .pause)) }
            usingYouTube = true
            youtube.handle(request)
        } else {
            if usingYouTube {
                usingYouTube = false
                youtube.destroy()
            }
            audio.handle(request)
        }
    }

    func poll() {
        if usingYouTube {
            if youtube.snapshot[StateKey.connected.rawValue] as? Bool == true {
                youtube.handle(AudioRequest(action: .status))
            }
        } else { onChange?() }
    }

    func importFiles(_ urls: [URL]) throws -> AudioImportResult { try audio.importFiles(urls) }
}
