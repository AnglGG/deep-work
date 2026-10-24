import Foundation

@MainActor public final class SoundController: @preconcurrency SoundSessionOutput {
    let storage: any SoundStorage
    let engine: any SoundEngine
    let audioControl: any SoundSessionControl
    let permute: ([String]) -> [String]
    var preferences: SoundPreferences
    var message = ""
    var undoItem: (YouTubeSource, Int)?
    var undoExpires = 0.0
    let now: () -> Double
    var hasActiveSession = false
    var sessionRunning = false
    var sessionReview = false
    var endedHandled = false
    var connecting = false
    var processing = false
    var unavailableIDs: Set<String> = []
    var pendingSource: String?
    var resumePosition: (String, Int, Double)?
    public var onChange: (() -> Void)?
    public init(storage: any SoundStorage, engine: any SoundEngine,
                audioControl: any SoundSessionControl,
                permute: @escaping ([String]) -> [String] = { $0.shuffled() },
                now: @escaping () -> Double = { Date().timeIntervalSince1970 }) throws {
        self.storage = storage; self.engine = engine; self.audioControl = audioControl
        self.now = now; self.permute = permute; preferences = SoundPreferences(try storage.load())
        engine.onChange = { [weak self] in self?.receivePlayback() }
        try engine.send(.volume(preferences.volume))
    }
    public var snapshot: SoundSnapshot {
        SoundSnapshot(sound: preferences.sound, volume: preferences.volume,
                      pauseSound: preferences.pauseSound, trackID: preferences.trackID,
                      youtubeURL: preferences.youtubeURL, library: preferences.library,
                      shuffle: preferences.shuffle, tracks: engine.tracks, playback: engine.snapshot,
                      message: message, canUndo: undoItem != nil && now() < undoExpires)
    }
    func update(_ change: (inout SoundPreferences) throws -> Void) throws {
        var next = preferences
        try change(&next)
        try storage.apply(next.patch())
        preferences = next
        onChange?()
    }
    public func report(_ error: Error) { message = error.localizedDescription; onChange?() }
    public func clearMessage() { message = ""; onChange?() }
    public func handle(_ intent: SoundSessionIntent) throws {
        switch intent {
        case .prepare: sessionReview = false; endedHandled = false; unavailableIDs = []
        case .play: hasActiveSession = true; sessionRunning = true; sessionReview = false; try play()
        case .pause:
            sessionRunning = false
            if preferences.pauseSound { connecting = false; try engine.send(.pause) }
        case .finish:
            hasActiveSession = false; sessionRunning = false; sessionReview = true; connecting = false
            pendingSource = nil; resumePosition = nil; try engine.send(.cancelConnection)
            try engine.send(.stop)
        }
        onChange?()
    }
    public func setSession(id: String, running: Bool, review: Bool) {
        hasActiveSession = !id.isEmpty && !review
        sessionRunning = running; sessionReview = review
        if preferences.queue.sessionID != id {
            preferences.queue.sessionID = id; preferences.queue.history = []; preferences.queue.needsNext = true
        }
    }
}
