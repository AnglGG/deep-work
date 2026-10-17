import Foundation

/// Typed state inside the controller; dictionaries exist only for the outgoing JSON wire shape.
struct YouTubeState: Encodable {
    var playlistTitle = ""
    var playing = false
    var connected = false
    let engine = "youtube"
    let sound = "youtube"
    var volume: Double? = 20
    var currentTime: Double? = 0
    var duration: Double? = 0
    var trackName: String? = ""
    var videoID: String? = ""
    var videoURL = ""
    let tracks: [String] = []
    let trackID = ""
    var error = ""
    let needsPermission = false
    var playerState: Int?
    var visibility: String?
    var muted: Bool?

    // Missing or non-finite IFrame data must never be interpolated into a player command.
    var commandVolume: Double {
        guard let volume, volume.isFinite else { return 20 }
        return volume
    }

    var wireValue: [String: Any] {
        guard let data = try? JSONEncoder().encode(self),
            let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return value
    }
}
