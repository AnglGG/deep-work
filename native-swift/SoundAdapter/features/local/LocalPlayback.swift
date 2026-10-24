import Foundation
import AVFoundation

extension NativeSoundEngine {
    func loadLocal(_ kind: AdapterKind, id: String, playing: Bool) throws {
        guard [.white, .pink, .brown, .music].contains(kind) else { throw AdapterFailure.missingItem }
        if kind == localKind, (kind != .music || localID == id), player != nil { return }
        let next: AVAudioPlayer
        if kind == .music {
            guard let track = library.items.first(where: { $0.id == id }),
                  let base = id.hasPrefix("bundled:") ? bundledDirectory : library.musicDirectory else {
                throw AdapterFailure.unavailable("La pista seleccionada ya no está disponible.")
            }
            next = try AVAudioPlayer(contentsOf: base.appendingPathComponent(track.file))
            next.numberOfLoops = 0
        } else {
            let folder = directory.appendingPathComponent("Noise")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(kind.rawValue + "-v1.wav")
            let cached = try? AVAudioPlayer(contentsOf: url)
            if cached == nil || abs((cached?.duration ?? 0) - 10) > 0.01 {
                try Self.noiseWAV(kind.rawValue).write(to: url, options: .atomic)
            }
            next = try AVAudioPlayer(contentsOf: url)
            next.numberOfLoops = -1
        }
        next.volume = outputMuted ? 0 : Float(volume / 100)
        guard next.prepareToPlay() else { throw AdapterFailure.unavailable("No se pudo preparar la salida de audio.") }
        player?.stop(); player?.delegate = nil
        player = next; next.delegate = self; localKind = kind
        if kind == .music { localID = id }
        if playing && !next.play() { throw AdapterFailure.unavailable("No se pudo iniciar la reproducción.") }
    }
    public func importFiles(_ urls: [URL]) throws -> AdapterImport {
        let result = try library.importFiles(urls)
        onChange?()
        return result
    }
    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, player === self.player else { return }
            do {
                guard flag else { throw AdapterFailure.unavailable("La reproducción de audio se ha interrumpido.") }
                let items = self.library.items
                if self.localKind == .music, !items.isEmpty {
                    let index = items.firstIndex(where: { $0.id == self.localID }) ?? 0
                    try self.loadLocal(.music, id: items[(index + 1) % items.count].id, playing: true)
                    if self.player?.isPlaying != true { self.player?.currentTime = 0; try self.send(.play) }
                }
            } catch { self.localError = error.localizedDescription }
            self.onChange?()
        }
    }
    public nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, player === self.player else { return }
            player.stop(); self.localError = error?.localizedDescription ?? "No se pudo decodificar el audio."
            self.onChange?()
        }
    }
}
