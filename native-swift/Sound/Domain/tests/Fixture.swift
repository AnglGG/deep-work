import Foundation
import SoundDomain

final class MemorySettings: SoundStorage {
    var values: [String: SoundValue] = ["youtubeLibrary": .array([])]
    var fails = false
    var writes = 0
    func load() throws -> [String: SoundValue] { values }
    func apply(_ patch: SoundPatch) throws {
        if fails { throw NSError(domain: "fixture-disk-full", code: 1) }
        writes += 1
        for key in patch.removing { values.removeValue(forKey: key) }
        values.merge(patch.values) { _, new in new }
    }
}
final class SessionControl: SoundSessionControl {
    var paused = false
    var rejects = false
    func setAudioPaused(_ value: Bool) throws {
        if rejects { throw SoundFailure.unavailable("No active session") }; paused = value
    }
}
@MainActor final class Player: SoundEngine {
    var snapshot = SoundPlayback()
    var tracks = [SoundTrack(id: "one", title: "Una pista"), SoundTrack(id: "two", title: "Otra pista")]
    var onChange: (() -> Void)?
    var fails = false
    var sourceURL = ""
    func send(_ command: SoundEngineCommand) throws {
        if fails { throw SoundFailure.unavailable("Sin conexión") }
        switch command {
        case .connect(let url):
            sourceURL = url; snapshot.sourceURL = url; snapshot.connected = true
            snapshot.playlist = ["aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"]
        case .loadLocal(_, let id): snapshot.sourceURL = ""; snapshot.trackID = id; snapshot.duration = 120
        case .play: snapshot.playing = true
        case .pause, .stop: snapshot.playing = false
        case .seek(let value): snapshot.currentTime = value
        case .video(let id, _): snapshot.trackID = id; snapshot.ended = false; snapshot.errorCode = 0; snapshot.error = ""; snapshot.currentTime = 0
        case .volume, .cancelConnection: break
        }
        onChange?()
    }
    func importFiles(_ urls: [URL]) throws -> SoundImportResult {
        SoundImportResult(imported: ["two"], rejected: [])
    }
}
