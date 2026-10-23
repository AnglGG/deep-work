import Foundation

enum BridgeChannel: String, CaseIterable {
    case store = "store"
    case status = "status"
    case audio = "audio"
    case calendar = "calendar"
    case haptic = "haptic"
    case appearance = "appearance"
}

enum AppearanceMode: String, CaseIterable {
    case system, light, dark
}

enum HapticKind: String, CaseIterable {
    case step = "step"
    case detent = "detent"
}

struct HapticRequest {
    let kind: HapticKind
    init?(_ message: Any) {
        guard let body = message as? [String: Any], body.count == 1,
              let value = body["kind"] as? String, let kind = HapticKind(rawValue: value)
        else { return nil }
        self.kind = kind
    }
}

enum AudioAction: String, CaseIterable {
    case status = "status"
    case play = "play"
    case pause = "pause"
    case stop = "stop"
    case volume = "volume"
    case select = "select"
    case next = "next"
    case previous = "previous"
    case changePlaylist = "changePlaylist"
    case cancelPlaylist = "cancelPlaylist"
    case shuffleMode = "shuffleMode"
    case connect = "connect"
    case `import` = "import"
}

enum CalendarChangeReason: String, CaseIterable {
    case storeChanged = "storeChanged"
    case foreground = "foreground"
}

enum CalendarAction: String, CaseIterable {
    case saveSegment = "saveSegment"
    case deleteSegment = "deleteSegment"
    case configure = "configure"
    case save = "save"
    case delete = "delete"
    case exists = "exists"
    case moveOccurrence = "moveOccurrence"
    case createOccurrence = "createOccurrence"
    case updateOccurrence = "updateOccurrence"
    case deleteOccurrence = "deleteOccurrence"
    case undoOccurrence = "undoOccurrence"
    case upcoming = "upcoming"
}

enum CommandName: String, CaseIterable {
    case open = "open"
    case toggle = "toggle"
    case sound = "sound"
    case finish = "finish"
    case next = "next"
    case previous = "previous"
}

enum CommandPrefix: String, CaseIterable {
    case sound = "sound:"
    case track = "track:"
    case musicTrack = "music-track:"
    case volume = "volume:"
}

enum StateKey: String, CaseIterable {
    case text = "text"
    case tooltip = "tooltip"
    case running = "running"
    case phase = "phase"
    case remaining = "remaining"
    case progress = "progress"
    case objective = "objective"
    case audio = "audio"
    case worked = "worked"
    case sound = "sound"
    case volume = "volume"
    case trackName = "trackName"
    case tracks = "tracks"
    case trackID = "trackID"
    case audioError = "audioError"
    case action = "action"
    case playlistURL = "playlistURL"
    case sessionID = "sessionID"
    case requestId = "requestId"
    case managedOnly = "managedOnly"
    case playing = "playing"
    case connected = "connected"
    case engine = "engine"
    case currentTime = "currentTime"
    case duration = "duration"
    case videoID = "videoID"
    case videoURL = "videoURL"
    case error = "error"
    case needsPermission = "needsPermission"
    case playlistIndex = "playlistIndex"
    case resumeTime = "resumeTime"
    case shuffle = "shuffle"
    case webViewAlive = "webViewAlive"
    case loadAttempts = "loadAttempts"
    case playerState = "playerState"
    case visibility = "visibility"
    case muted = "muted"
    case youtubeIndex = "youtubeIndex"
    case youtubeTime = "youtubeTime"
    case youtubeShuffle = "youtubeShuffle"
    case playlistID = "playlistID"
    case bag = "bag"
    case cursor = "cursor"
    case currentID = "currentID"
    case lastPlayedID = "lastPlayedID"
    case history = "history"
    case needsNext = "needsNext"
    case youtubeShuffleEnabled = "youtubeShuffleEnabled"
    case playlistTitle = "playlistTitle"
    case playlistLoading = "playlistLoading"
    case playlistError = "playlistError"
    case youtubeURL = "youtubeURL"
    case settings = "settings"
    case version = "version"
    case sessions = "sessions"
    case active = "active"
    case calendarDeletions = "calendarDeletions"
    case mode = "mode"
    case appearance = "appearance"
    case minutes = "minutes"
    case pauseSound = "pauseSound"
    case dailyGoalMin = "dailyGoalMin"
    case calendarEnabled = "calendarEnabled"
    case calendarID = "calendarID"
    case calendarVisibleIDs = "calendarVisibleIDs"
    case numberOfLoops = "numberOfLoops"
    case outputMuted = "outputMuted"
    case outputGain = "outputGain"
    case id = "id"
    case title = "title"
    case artist = "artist"
    case license = "license"
    case source = "source"
}

enum SoundName: String, CaseIterable {
    case white = "white"
    case pink = "pink"
    case brown = "brown"
    case music = "music"
    case youtube = "youtube"
    case silent = "silent"
}

/// Decoded once by the bridge. Optional fields preserve the legacy defaults in each consumer.
struct AudioRequest {
    let actionName: String
    let action: AudioAction?
    var sound: String?
    var volume: Double?
    var trackID: String?
    var playlistURL: String?
    var youtubeShuffleEnabled: Bool?
    var sessionID: String?
    var requestId: Int?

    init(action: AudioAction) {
        self.action = action
        actionName = action.rawValue
    }

    init(_ message: [String: Any]) {
        actionName = message[StateKey.action.rawValue] as? String ?? AudioAction.status.rawValue
        action = AudioAction(rawValue: actionName)
        sound = message[StateKey.sound.rawValue] as? String
        volume = (message[StateKey.volume.rawValue] as? NSNumber)?.doubleValue
        trackID = message[StateKey.trackID.rawValue] as? String
        playlistURL = message[StateKey.playlistURL.rawValue] as? String
        youtubeShuffleEnabled = message[StateKey.youtubeShuffleEnabled.rawValue] as? Bool
        sessionID = message[StateKey.sessionID.rawValue] as? String
        requestId = message[StateKey.requestId.rawValue] as? Int
    }
}

struct StatusTrack: Hashable {
    let id: String
    let title: String
    let artist: String?
    let license: String?
    let source: String?
    init(_ value: [String: String]) {
        id = value[StateKey.id.rawValue] ?? ""
        title = value[StateKey.title.rawValue] ?? "Música"
        artist = value[StateKey.artist.rawValue]
        license = value[StateKey.license.rawValue]
        source = value[StateKey.source.rawValue]
    }
}

struct NativeStatus {
    let mode: String
    let text: String
    let tooltip: String
    let running: Bool
    let phase: String
    let remaining: String?
    let progress: Double
    let objective: String
    let worked: String
    let audio: Bool
    let sound: String
    let volume: Double
    let trackName: String
    let trackID: String
    let tracks: [StatusTrack]
    let audioError: Bool

    init(_ info: [String: Any]) {
        mode = info[StateKey.mode.rawValue] as? String ?? "timer"
        text = info[StateKey.text.rawValue] as? String ?? "◒"
        tooltip = info[StateKey.tooltip.rawValue] as? String ?? "Deep Work"
        running = info[StateKey.running.rawValue] as? Bool ?? false
        phase = info[StateKey.phase.rawValue] as? String ?? "ready"
        remaining = info[StateKey.remaining.rawValue] as? String
        progress = info[StateKey.progress.rawValue] as? Double ?? 0
        objective = info[StateKey.objective.rawValue] as? String ?? ""
        worked = info[StateKey.worked.rawValue] as? String ?? ""
        audio = info[StateKey.audio.rawValue] as? Bool ?? false
        sound = info[StateKey.sound.rawValue] as? String ?? SoundName.white.rawValue
        volume = info[StateKey.volume.rawValue] as? Double ?? 20
        trackName = info[StateKey.trackName.rawValue] as? String ?? ""
        trackID = info[StateKey.trackID.rawValue] as? String ?? ""
        tracks = (info[StateKey.tracks.rawValue] as? [[String: String]] ?? []).map(StatusTrack.init)
        audioError = info[StateKey.audioError.rawValue] as? Bool ?? false
    }
}

/// The wire command still uses the original string, including parameter prefixes.
enum Command {
    case named(CommandName)
    case sound(SoundName)
    case track(String)
    case musicTrack(String)
    case volume(Int)

    init?(wireValue: String) {
        if let name = CommandName(rawValue: wireValue) { self = .named(name); return }
        for prefix in CommandPrefix.allCases where wireValue.hasPrefix(prefix.rawValue) {
            let value = String(wireValue.dropFirst(prefix.rawValue.count))
            switch prefix {
            case .sound:
                guard let sound = SoundName(rawValue: value) else { return nil }
                self = .sound(sound)
            case .track: self = .track(value)
            case .musicTrack: self = .musicTrack(value)
            case .volume: self = .volume(Int(value) ?? 0)
            }
            return
        }
        return nil
    }

    var wireValue: String {
        switch self {
        case .named(let name): return name.rawValue
        case .sound(let sound): return CommandPrefix.sound.rawValue + sound.rawValue
        case .track(let id): return CommandPrefix.track.rawValue + id
        case .musicTrack(let id): return CommandPrefix.musicTrack.rawValue + id
        case .volume(let value): return CommandPrefix.volume.rawValue + String(value)
        }
    }
}
