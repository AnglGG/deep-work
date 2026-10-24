import Foundation

public enum SoundKind: String, CaseIterable, Sendable {
    case brown, pink, white, music, youtube, silent
    public var title: String {
        switch self {
        case .brown: return "Ruido marrón"
        case .pink: return "Ruido rosa"
        case .white: return "Ruido blanco"
        case .music: return "Música"
        case .youtube: return "YouTube"
        case .silent: return "Silencio"
        }
    }
}
public struct SoundTrack: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let license: String
    public init(id: String, title: String, artist: String = "", license: String = "") {
        self.id = id; self.title = title; self.artist = artist; self.license = license
    }
}
public struct SoundPlayback: Sendable {
    public var sourceURL = ""
    public var playlistTitle = ""
    public var playing = false
    public var connected = false
    public var loading = false
    public var currentTime = 0.0
    public var duration = 0.0
    public var trackID = ""
    public var title = ""
    public var errorCode = 0
    public var error = ""
    public var playlist: [String] = []
    public var ended = false
    public init() {}
}
public enum SoundEngineCommand: Sendable {
    case loadLocal(SoundKind, String), connect(String), play, pause, stop
    case volume(Double), seek(Double), video(String, Int), cancelConnection
}
@MainActor public protocol SoundEngine: AnyObject {
    var snapshot: SoundPlayback { get }
    var tracks: [SoundTrack] { get }
    var onChange: (() -> Void)? { get set }
    func send(_ command: SoundEngineCommand) throws
    func importFiles(_ urls: [URL]) throws -> SoundImportResult
}
public struct SoundImportResult: Sendable {
    public let imported: [String]
    public let rejected: [String]
    public init(imported: [String], rejected: [String]) {
        self.imported = imported; self.rejected = rejected
    }
}
public enum SoundFailure: LocalizedError {
    case invalidSource, missingItem, invalidTitle, unavailable(String)
    public var errorDescription: String? {
        switch self {
        case .invalidSource: return "Pega un enlace de YouTube válido."
        case .missingItem: return "La selección ya no está disponible."
        case .invalidTitle: return "Escribe un nombre."
        case .unavailable(let text): return text
        }
    }
}
