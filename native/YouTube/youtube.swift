import Foundation

@MainActor
final class YouTubeAudioController {
    static let defaultPlaylistURL = "https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi"
    private var playlistID = "PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi"
    private let playback: YouTubePlayback
    private var playerAlive = false
    private var timer: Timer?
    private var desiredPlaying = false
    private var ready = false
    private var polling = false
    private var generation = 0
    private var attempts = 0
    private var resumePending = false
    private var skips = 0
    private var deadline = Date.distantFuture
    private var index = 0
    private var second = 0.0
    // The consumed prefix plus remaining suffix form one permutation, persisted by ID.
    private var playlist: [String] = []
    private var bag: [String] = []
    private var cursor = 0
    private var currentID = ""
    private var lastPlayedID = ""
    private var sessionID = ""
    private var history: [String] = []
    private var needsNext = false
    private var state = YouTubeState()
    var onChange: (([String: Any]) -> Void)?
    var snapshot: [String: Any] {
        var value = state.wireValue
        value[StateKey.playlistIndex.rawValue] = index
        value[StateKey.resumeTime.rawValue] = second
        value[StateKey.shuffle.rawValue] = [
            StateKey.playlistID.rawValue: playlistID, StateKey.bag.rawValue: bag, StateKey.cursor.rawValue: cursor, StateKey.currentID.rawValue: currentID,
            StateKey.lastPlayedID.rawValue: lastPlayedID, StateKey.sessionID.rawValue: sessionID, StateKey.history.rawValue: history, StateKey.needsNext.rawValue: needsNext,
        ]
        value[StateKey.webViewAlive.rawValue] = playerAlive
        value[StateKey.loadAttempts.rawValue] = attempts
        return value
    }
    var isBusy: Bool { playerAlive && !ready }
    init(playback: YouTubePlayback) { self.playback = playback }
    func restore(_ settings: YouTubeRestore) {
        index = settings.index
        second = settings.time
        state.currentTime = second
        if let saved = settings.shuffle, saved.playlistID == playlistID {
            bag = saved.bag
            // Ignore malformed persisted permutations rather than repeat IDs.
            if Set(bag).count != bag.count { bag = [] }
            cursor = min(bag.count, max(0, saved.cursor))
            currentID = saved.currentID
            lastPlayedID = saved.lastPlayedID
            sessionID = saved.sessionID
            history = saved.history
            needsNext = saved.needsNext
        }
    }
    func handle(_ message: AudioRequest) {
        if let url = message.playlistURL,
            let parts = URLComponents(string: url), parts.scheme == "https",
            ["youtube.com", "www.youtube.com"].contains(parts.host ?? ""),
            let id = parts.queryItems?.first(where: { $0.name == "list" })?.value,
            id.range(of: "^[A-Za-z0-9_-]{10,100}$", options: .regularExpression) != nil, id != playlistID
        {
            destroy()
            playlistID = id
            index = 0
            second = 0
            playlist = []
            bag = []
            cursor = 0
            currentID = ""
            lastPlayedID = ""
            history = []
            sessionID = ""
        }
        if let volume = message.volume, volume.isFinite {
            state.volume = min(100, max(0, volume))
        }
        switch message.action {
        case .play, .connect:
            let requestedSession = message.sessionID ?? ""
            if requestedSession != sessionID {
                sessionID = requestedSession
                history = []
                needsNext = true
            } else if currentID.isEmpty {
                needsNext = true
            }
            desiredPlaying = true
            deadline = Date().addingTimeInterval(18)
            if !playerAlive {
                attempts = 0
                skips = 0
                create()
            } else if ready {
                if needsNext { advance() } else { sendPlayerCommand("player.setVolume(\(state.commandVolume));player.playVideo()") }
            }
        case .pause, .stop:
            desiredPlaying = false
            if ready { sendPlayerCommand("player.pauseVideo()") }
            state.playing = false
            emit()
        case .next, .previous:
            guard ready else {
                emit()
                return
            }
            deadline = Date().addingTimeInterval(18)
            if message.action == .previous {
                if history.last == currentID && history.count > 1 { history.removeLast() }
                select(history.last ?? currentID)
            } else {
                advance()
            }
        case .volume: if ready { sendPlayerCommand("player.setVolume(\(state.commandVolume))") } else { emit() }
        case .status: if !playerAlive { emit() } else { poll() }
        default: emit()
        }
    }
    func destroy() {
        generation += 1
        desiredPlaying = false
        ready = false
        polling = false
        timer?.invalidate()
        timer = nil
        playback.stop()
        playerAlive = false
        state.playing = false
        state.connected = false
        emit()
    }
    private func create() {
        generation += 1
        ready = false
        polling = false
        resumePending = true
        state.connected = false
        state.playing = false
        state.error = "Conectando con YouTube…"
        playerAlive = true
        deadline = Date().addingTimeInterval(playback.connectionTimeout)
        playback.load(playlistID)
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        timer = t
        RunLoop.main.add(t, forMode: .common)
        emit()
    }
    func sendPlayerCommand(_ script: String) {
        let token = generation
        playback.evaluate(script) { [weak self] _, _ in
            guard let self, self.generation == token else { return }
            self.poll()
        }
    }
    private func poll() {
        guard playerAlive, !polling else { return }
        polling = true
        let token = generation
        playback.evaluate(
            """
            (function(){if(!window.ready)return {ready:false};var d=player.getVideoData()||{},e=playerError,ended=playerEnded;playerError=0;playerEnded=false;
            return {ready:true,playerState:player.getPlayerState(),currentTime:player.getCurrentTime(),duration:player.getDuration(),
            playlist:player.getPlaylist()||[],ended:ended,playlistIndex:player.getPlaylistIndex(),volume:player.getVolume(),muted:player.isMuted(),trackName:d.title||'',videoID:d.video_id||'',playerError:e,visibility:document.visibilityState};})()
            """
        ) { [weak self] result, error in
            guard let self, self.generation == token else { return }
            self.polling = false
            guard error == nil, let info = result as? [String: Any], info["ready"] as? Bool == true else {
                if Date() > self.deadline { self.connectionFailed() }
                return
            }
            self.acceptPlayerSnapshot(info)

        }
    }
    private func acceptPlayerSnapshot(_ info: [String: Any]) {
        let ids = info["playlist"] as? [String] ?? []
        guard !ids.isEmpty else {
            if Date() > deadline { connectionFailed() }
            return
        }
        let previousPlaylist = playlist
        reconcile(ids)
        if ready && previousPlaylist != playlist {
            if playlist.contains(currentID) {
                select(currentID, at: second)
            } else {
                advance()
            }
            return
        }
        if !ready {
            ready = true
            state.connected = true
            state.error = ""
            if needsNext || !ids.contains(currentID) {
                advance()
            } else {
                select(currentID, at: second)
            }
            return
        }
        let code = info["playerError"] as? Int ?? 0
        if [100, 101, 150, 2, 5].contains(code) {
            skips += 1
            if skips <= playlist.count {
                advance()
            } else {
                desiredPlaying = false
                sendPlayerCommand("player.pauseVideo()")
                state.error = "No hay vídeos disponibles en esta lista."
                emit()
            }
            return
        }
        if !resumePending && (info["ended"] as? Bool == true || info[StateKey.playerState.rawValue] as? Int == 0) {
            advance()
            return
        }
        restorePositionOrUpdatePlayback(info)
    }

    private func restorePositionOrUpdatePlayback(_ info: [String: Any]) {
        // Loading returns time 0 and sometimes index -1. Do not overwrite the saved
        // position until the requested recording is actually ready to seek.
        if resumePending {
            if [1, 2, 5].contains(info[StateKey.playerState.rawValue] as? Int ?? -1), info[StateKey.playlistIndex.rawValue] as? Int == index,
                !(info[StateKey.videoID.rawValue] as? String ?? "").isEmpty
            {
                resumePending = false
                sendPlayerCommand(
                    "player.seekTo(\(second),true);\(desiredPlaying ? "player.playVideo()" : "player.pauseVideo()")"
                )
            } else if Date() > deadline {
                connectionFailed()
            }
            return
        }
        // Ignore the IFrame's automatic sequential transition; our selection owns order.
        guard info[StateKey.videoID.rawValue] as? String == currentID else { return }
        updatePlayback(info)
    }

    private func updatePlayback(_ info: [String: Any]) {
        let playing = info[StateKey.playerState.rawValue] as? Int == 1
        if playing {
            lastPlayedID = currentID
            if history.last != currentID { history.append(currentID) }
        }
        if playing {
            skips = 0
            state.error = ""
        }
        if desiredPlaying && !playing && Date() > deadline {
            connectionFailed()
            return
        }
        if playing { deadline = Date().addingTimeInterval(18) }
        state.currentTime = info[StateKey.currentTime.rawValue] as? Double
        state.duration = info[StateKey.duration.rawValue] as? Double
        state.volume = info[StateKey.volume.rawValue] as? Double
        state.trackName = info[StateKey.trackName.rawValue] as? String
        state.videoID = info[StateKey.videoID.rawValue] as? String
        state.playerState = info[StateKey.playerState.rawValue] as? Int
        state.visibility = info[StateKey.visibility.rawValue] as? String
        state.muted = info[StateKey.muted.rawValue] as? Bool
        if let id = info[StateKey.videoID.rawValue] as? String, !id.isEmpty {
            state.videoURL = "https://www.youtube.com/watch?v=\(id)&list=\(playlistID)"
        }
        state.playing = playing && desiredPlaying
        if !desiredPlaying && playing { sendPlayerCommand("player.pauseVideo()") }
        index = max(0, info[StateKey.playlistIndex.rawValue] as? Int ?? index)
        second = max(0, (info[StateKey.currentTime.rawValue] as? NSNumber)?.doubleValue ?? second)
        emit()
    }

    private func reconcile(_ ids: [String]) {
        let unique = ids.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        playlist = unique
        let existing = Set(unique)
        let consumed = bag.prefix(cursor).filter { existing.contains($0) }
        let remaining = bag.dropFirst(cursor).filter { existing.contains($0) }
        let added = unique.filter { !bag.contains($0) }.shuffled()
        bag = consumed + remaining + added
        cursor = consumed.count
        history = history.filter { existing.contains($0) }
    }
    private func advance() {
        guard !playlist.isEmpty else { return }
        if cursor >= bag.count {
            bag = playlist.shuffled()
            cursor = 0
        }
        // Includes previews and returning through history at the end of a cycle.
        if bag.count - cursor > 1 && bag[cursor] == lastPlayedID,
            let other = (cursor + 1..<bag.count).first(where: { bag[$0] != lastPlayedID })
        {
            bag.swapAt(cursor, other)
        }
        // History can revisit the sole remaining ID from an earlier cycle.
        // It has then already sounded: consume it before refilling, never repeat it.
        if playlist.count > 1 && cursor == bag.count - 1 && bag[cursor] == lastPlayedID {
            cursor += 1
            advance()
            return
        }
        let id = bag[cursor]
        cursor += 1
        needsNext = false
        select(id)
    }
    private func select(_ id: String, at time: Double = 0) {
        guard let target = playlist.firstIndex(of: id) else { return }
        currentID = id
        index = target
        second = time
        resumePending = true
        deadline = Date().addingTimeInterval(18)
        state.currentTime = time
        state.playing = false
        state.videoID = id
        emit()
        sendPlayerCommand(
            "playerError=0;playerEnded=false;player.setVolume(\(state.commandVolume));player.playVideoAt(\(target));\(desiredPlaying ? "" : "player.pauseVideo();")"
        )
    }
    func connectionFailed() {
        let retry = desiredPlaying && attempts < 2
        let savedAttempts = attempts + 1
        destroy()
        attempts = savedAttempts
        state.error = "Sin conexión con YouTube"
        emit()
        if retry {
            desiredPlaying = true
            let token = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.generation == token, self.desiredPlaying else { return }
                self.create()
            }
        }
    }


    private func emit() { onChange?(snapshot) }
}
