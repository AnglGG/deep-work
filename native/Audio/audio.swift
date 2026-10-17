@preconcurrency import AVFoundation
import Foundation

struct AudioImportResult {
    let imported: [String]
    let rejected: [String]
}

/// Owns playback independently of WKWebView visibility and JavaScript timers.
@MainActor
final class LocalAudioController: NSObject, @preconcurrency AVAudioPlayerDelegate {
    private struct Track: Codable {
        let id: String
        let file: String
        let title: String
        let artist: String
        let license: String
        let source: String
        let originalName: String?

        var publicValue: [String: Any] {
            [StateKey.id.rawValue: id, StateKey.title.rawValue: title, StateKey.artist.rawValue: artist, StateKey.license.rawValue: license, StateKey.source.rawValue: source]
        }
    }

    private let directory: URL
    private let bundledDirectory: URL?
    private var tracks: [Track] = []
    private var importedTracks: [Track] = []
    private var noisePlayers: [String: AVAudioPlayer] = [:]
    private var player: AVAudioPlayer?
    private var sound = "white"
    private var volume = 20.0
    private let outputMuted: Bool
    private var outputGain: Float { outputMuted ? 0 : Float(volume / 100) }
    private var trackID = ""
    private var lastError = ""
    var onChange: (([String: Any]) -> Void)?
    // Optional sink: verification can diagnose a failed prepare/play without retries.
    var onDiagnostic: (([String: Any]) -> Void)?

    private func trace(_ event: String, _ details: [String: Any] = [:]) {
        guard let onDiagnostic else { return }
        onDiagnostic(details.merging([
            "event": event, "uptime": ProcessInfo.processInfo.systemUptime,
            "sound": sound, "playing": player?.isPlaying ?? false,
        ]) { _, new in new })
    }

    private func startPlayback(_ candidate: AVAudioPlayer) -> Bool {
        let started = candidate.play()
        trace("play-result", ["started": started, "duration": candidate.duration,
                              "deviceTime": candidate.deviceCurrentTime, "currentTime": candidate.currentTime])
        return started
    }

    var snapshot: [String: Any] {
        [
            StateKey.playing.rawValue: player?.isPlaying ?? false, StateKey.sound.rawValue: sound, StateKey.volume.rawValue: volume,
            StateKey.trackID.rawValue: trackID, StateKey.trackName.rawValue: selectedTrack?.title ?? "",
            StateKey.tracks.rawValue: tracks.map(\.publicValue), StateKey.currentTime.rawValue: player?.currentTime ?? 0,
            StateKey.duration.rawValue: player?.duration ?? 0, StateKey.error.rawValue: lastError, StateKey.engine.rawValue: "native",
            StateKey.numberOfLoops.rawValue: player?.numberOfLoops ?? 0, StateKey.outputMuted.rawValue: outputMuted,
            StateKey.outputGain.rawValue: player?.volume ?? outputGain,
        ]
    }

    init(directory: URL, bundledDirectory: URL?, outputMuted: Bool = false) {
        self.outputMuted = outputMuted
        self.directory = directory
        self.bundledDirectory = bundledDirectory
        super.init()
        do {
            try FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
        } catch {
            lastError = "No se pudo abrir la biblioteca: \(error.localizedDescription)"
        }
        do {
            if FileManager.default.fileExists(atPath: indexURL.path) {
                importedTracks = try JSONDecoder().decode([Track].self, from: Data(contentsOf: indexURL))
                // Index paths are filenames, never paths outside the library.
                importedTracks = importedTracks.filter { $0.file == URL(fileURLWithPath: $0.file).lastPathComponent }
            }
        } catch {
            lastError = "No se pudo cargar la biblioteca: \(error.localizedDescription)"
        }
        loadBundledTracks()
        tracks += importedTracks
        trackID = tracks.first?.id ?? ""
    }

    private var musicDirectory: URL { directory.appendingPathComponent("Music", isDirectory: true) }
    private var indexURL: URL { directory.appendingPathComponent("music-index.json") }
    private var selectedTrack: Track? { tracks.first { $0.id == trackID } }

    func handle(_ message: AudioRequest) {
        trace("request", ["action": message.actionName, "requestID": message.requestId ?? -1])
        if message.action != .status { lastError = "" }
        defer { emit() }
        do {
            switch message.action {
            case .status: break
            case .play:
                let requestedSound = message.sound ?? sound
                guard ["white", "pink", "brown", "music"].contains(requestedSound) else {
                    throw failure("Sonido desconocido: \(requestedSound).")
                }
                if let requestedVolume = message.volume { setVolume(requestedVolume) }
                let suppliedID = message.trackID ?? ""
                let requestedID = suppliedID.isEmpty ? trackID : suppliedID
                if requestedSound != sound || (requestedSound == "music" && requestedID != trackID) || player == nil {
                    try replacePlayer(sound: requestedSound, trackID: requestedID, playing: true)
                } else if let player, !startPlayback(player) {
                    throw failure("No se pudo iniciar la reproducción.")
                }
            case .pause: player?.pause()
            case .stop:
                player?.stop()
                player?.currentTime = 0
            case .volume:
                guard let value = message.volume else { throw failure("Falta el volumen.") }
                setVolume(value)
            case .select:
                guard let id = message.trackID else { throw failure("Falta la pista.") }
                try replacePlayer(sound: "music", trackID: id, playing: player?.isPlaying ?? false)
            case .next, .previous:
                try moveTrack(by: message.action == .next ? 1 : -1, playing: player?.isPlaying ?? false)
            default: throw failure("Acción de audio desconocida: \(message.actionName).")
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Invalid files are reported individually; successful files are committed atomically as a batch.
    /// A filesystem/index failure throws, rolls back the new copies, and leaves the old library intact.
    @discardableResult
    func importFiles(_ urls: [URL]) throws -> AudioImportResult {
        var additions: [Track] = []
        var copied: [URL] = []
        var rejected: [String] = []
        lastError = ""
        do {
            try FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    guard FileManager.default.fileExists(atPath: url.path) else {
                        throw failure("No se encuentra el archivo.")
                    }
                    guard ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf"].contains(url.pathExtension.lowercased())
                    else {
                        throw failure("Formato de audio no compatible.")
                    }
                    let probe = try AVAudioPlayer(contentsOf: url)
                    guard probe.duration > 0 else { throw failure("El archivo no contiene audio reproducible.") }
                    let id = UUID().uuidString
                    let filename = id + "." + url.pathExtension.lowercased()
                    let destination = musicDirectory.appendingPathComponent(filename)
                    try FileManager.default.copyItem(at: url, to: destination)
                    copied.append(destination)
                    additions.append(
                        Track(
                            id: "local:" + id, file: filename,
                            title: url.deletingPathExtension().lastPathComponent,
                            artist: "Biblioteca personal", license: "Archivo local", source: "",
                            originalName: url.lastPathComponent))
                } catch {
                    let reason =
                        (error as NSError).domain == NSOSStatusErrorDomain
                        ? "El archivo no contiene audio compatible." : error.localizedDescription
                    rejected.append("\(url.lastPathComponent): \(reason)")
                }
            }
            if !additions.isEmpty {
                let updated = importedTracks + additions
                let data = try JSONEncoder().encode(updated)
                try data.write(to: indexURL, options: .atomic)
                importedTracks = updated
                tracks += additions
                if trackID.isEmpty { trackID = tracks.first?.id ?? "" }
            }
            lastError = rejected.joined(separator: "\n")
            emit()
            return AudioImportResult(imported: additions.map(\.id), rejected: rejected)
        } catch {
            for url in copied { try? FileManager.default.removeItem(at: url) }
            lastError = "No se pudo guardar la biblioteca: \(error.localizedDescription)"
            emit()
            throw error
        }
    }

    private func loadBundledTracks() {
        guard let bundledDirectory else { return }
        let urls =
            (try? FileManager.default.contentsOfDirectory(at: bundledDirectory, includingPropertiesForKeys: nil)) ?? []
        let manifestURL = bundledDirectory.appendingPathComponent("manifest.json")
        var metadata: [[String: Any]] = []
        if let data = try? Data(contentsOf: manifestURL), let value = try? JSONSerialization.jsonObject(with: data) {
            metadata = (value as? [[String: Any]]) ?? (value as? [String: Any])?[StateKey.tracks.rawValue] as? [[String: Any]] ?? []
        }
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard ["mp3", "m4a", "wav"].contains(url.pathExtension.lowercased()),
                let probe = try? AVAudioPlayer(contentsOf: url), probe.duration > 0
            else { continue }
            let info = metadata.first { $0["file"] as? String == url.lastPathComponent } ?? [:]
            tracks.append(
                Track(
                    id: "bundled:" + url.lastPathComponent, file: url.lastPathComponent,
                    title: info[StateKey.title.rawValue] as? String ?? url.deletingPathExtension().lastPathComponent,
                    artist: info[StateKey.artist.rawValue] as? String ?? "", license: info[StateKey.license.rawValue] as? String ?? "",
                    source: info[StateKey.source.rawValue] as? String ?? "", originalName: nil))
        }
    }

    private func setVolume(_ value: Double) {
        volume = value.isFinite ? min(100, max(0, value)) : 0
        player?.volume = outputGain
    }

    private func replacePlayer(sound requestedSound: String, trackID requestedID: String, playing: Bool) throws {
        let next: AVAudioPlayer
        if requestedSound == "music" {
            guard let track = tracks.first(where: { $0.id == requestedID }) else {
                throw failure(
                    tracks.isEmpty
                        ? "La biblioteca de música está vacía." : "La pista seleccionada ya no está disponible.")
            }
            let base = track.id.hasPrefix("bundled:") ? bundledDirectory : musicDirectory
            guard let base else { throw failure("No se encuentra la carpeta de música.") }
            let url = base.appendingPathComponent(track.file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw failure("No se encuentra «\(track.title)» en la biblioteca.")
            }
            do { next = try AVAudioPlayer(contentsOf: url) } catch {
                throw failure("No se pudo leer el audio de «\(track.title)».")
            }
            next.numberOfLoops = 0
        } else {
            next = try noisePlayer(requestedSound)
            next.numberOfLoops = -1
        }
        next.volume = outputGain
        let prepared = next.prepareToPlay()
        trace("prepare-result", ["prepared": prepared, "requestedSound": requestedSound, "duration": next.duration])
        guard prepared else { throw failure("No se pudo preparar la salida de audio.") }
        player?.stop()
        player?.currentTime = 0
        player?.delegate = nil
        player = next
        sound = requestedSound
        if requestedSound == "music" { trackID = requestedID }
        next.delegate = self
        next.currentTime = 0
        if playing && !startPlayback(next) { throw failure("No se pudo iniciar la reproducción.") }
    }

    private func moveTrack(by delta: Int, playing: Bool) throws {
        guard !tracks.isEmpty else { throw failure("La biblioteca de música está vacía.") }
        let current = tracks.firstIndex { $0.id == trackID } ?? (delta > 0 ? -1 : 0)
        let next = (current + delta + tracks.count) % tracks.count
        try replacePlayer(sound: "music", trackID: tracks[next].id, playing: playing)
    }

    func audioPlayerDidFinishPlaying(_ finishedPlayer: AVAudioPlayer, successfully flag: Bool) {
        guard finishedPlayer === player else { return }
        lastError = ""
        do {
            guard flag else { throw failure("La reproducción de audio se ha interrumpido.") }
            if sound == "music" { try moveTrack(by: 1, playing: true) }
        } catch { lastError = error.localizedDescription }
        emit()
    }

    func audioPlayerDecodeErrorDidOccur(_ failedPlayer: AVAudioPlayer, error: (any Error)?) {
        guard failedPlayer === player else { return }
        trace("decode-error", ["error": error?.localizedDescription ?? "unknown"])
        failedPlayer.stop()
        lastError = error?.localizedDescription ?? "No se pudo decodificar el audio."
        emit()
    }

    private func emit() { onChange?(snapshot) }
    private func failure(_ text: String) -> NSError {
        NSError(domain: "DeepWork.Audio", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }

    private func noisePlayer(_ type: String) throws -> AVAudioPlayer {
        if let cached = noisePlayers[type] { return cached }
        let cache = directory.appendingPathComponent("Noise", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let url = cache.appendingPathComponent("\(type)-v1.wav")
        let data: Data
        if let saved = try? Data(contentsOf: url), let decoded = try? AVAudioPlayer(data: saved),
            abs(decoded.duration - 10) < 0.01
        {
            data = saved
        } else {
            data = Self.noiseWAV(type)
            try data.write(to: url, options: .atomic)
        }
        let result = try AVAudioPlayer(data: data)
        noisePlayers[type] = result
        return result
    }

    /// Same filters, seam crossfade, and 0.18 RMS target as the web player.
    private static func noiseWAV(_ type: String) -> Data {
        let rate = 48_000
        let length = rate * 10
        let fade = rate / 4
        var raw = [Double](repeating: 0, count: length + fade)
        var b0 = 0.0
        var b1 = 0.0
        var b2 = 0.0
        var b3 = 0.0
        var b4 = 0.0
        var b5 = 0.0
        var b6 = 0.0
        var last = 0.0
        var rng = SystemRandomNumberGenerator()
        for i in raw.indices {
            let w = Double.random(in: -1...1, using: &rng)
            if type == "pink" {
                b0 = 0.99886 * b0 + w * 0.0555179
                b1 = 0.99332 * b1 + w * 0.0750759
                b2 = 0.969 * b2 + w * 0.153852
                b3 = 0.8665 * b3 + w * 0.3104856
                b4 = 0.55 * b4 + w * 0.5329522
                b5 = -0.7616 * b5 - w * 0.016898
                raw[i] = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
                b6 = w * 0.115926
            } else if type == "brown" {
                last = (last + 0.02 * w) / 1.02
                raw[i] = last
            } else {
                raw[i] = w
            }
        }
        for i in 0..<fade {
            let k = Double(i) / Double(fade)
            raw[i] = raw[length + i] * (1 - k) + raw[i] * k
        }
        let rms = sqrt(raw.prefix(length).reduce(0) { $0 + $1 * $1 } / Double(length))
        let scale = 0.18 / rms
        var data = Data()
        func text(_ string: String) { data.append(contentsOf: string.utf8) }
        func u16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        func u32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        text("RIFF")
        u32(UInt32(36 + length * 2))
        text("WAVEfmt ")
        u32(16)
        u16(1)
        u16(1)
        u32(UInt32(rate))
        u32(UInt32(rate * 2))
        u16(2)
        u16(16)
        text("data")
        u32(UInt32(length * 2))
        for sample in raw.prefix(length) {
            let pcm = Int16((min(1, max(-1, sample * scale)) * 32767).rounded())
            u16(UInt16(bitPattern: pcm))
        }
        return data
    }
}
