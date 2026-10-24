import Foundation

@MainActor
final class YouTubeAudioController {
    nonisolated static let defaultPlaylistURL = "https://www.youtube.com/playlist?list=PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe"
    private var playlistID = "PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe"
    private var playback: any YouTubePlayback
    private let makePlayback: (() -> any YouTubePlayback)?
    private var pendingList: YouTubeAudioController?
    private var playlistError = ""
    private var changeDeadline: Timer?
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
    private var queue = YouTubeQueue()
    private var state = YouTubeState()
    private var lastPublished: NSDictionary?
    private var confirmationPending = false
    var onChange: (([String: Any]) -> Void)?
    var onDiagnostic: (([String: Any]) -> Void)?

    private func trace(_ event: String, _ details: [String: Any] = [:]) {
        guard let onDiagnostic else { return }
        onDiagnostic(details.merging([
            "event": event, "uptime": ProcessInfo.processInfo.systemUptime,
            "generation": generation, "desiredPlaying": desiredPlaying,
            "resumePending": resumePending, "ready": ready, "index": index,
            "second": second, "currentID": queue.currentID,
        ]) { _, new in new })
    }
    var snapshot: [String: Any] {
        var value = state.wireValue
        value[StateKey.playlistURL.rawValue] = YouTubeList.url(playlistID)
        value[StateKey.playlistLoading.rawValue] = pendingList != nil
        value[StateKey.playlistError.rawValue] = playlistError
        value[StateKey.youtubeShuffleEnabled.rawValue] = queue.shuffleEnabled
        value[StateKey.playlistIndex.rawValue] = index
        value[StateKey.resumeTime.rawValue] = second
        value[StateKey.shuffle.rawValue] = [
            StateKey.playlistID.rawValue: playlistID, StateKey.bag.rawValue: queue.bag, StateKey.cursor.rawValue: queue.cursor, StateKey.currentID.rawValue: queue.currentID,
            StateKey.lastPlayedID.rawValue: queue.lastPlayedID, StateKey.sessionID.rawValue: queue.sessionID, StateKey.history.rawValue: queue.history, StateKey.needsNext.rawValue: queue.needsNext,
        ]
        value[StateKey.webViewAlive.rawValue] = playerAlive
        value[StateKey.loadAttempts.rawValue] = attempts
        return value
    }
    var isBusy: Bool { playerAlive && !ready }
    init(playback: any YouTubePlayback, makePlayback: (() -> any YouTubePlayback)? = nil) {
        self.playback = playback
        self.makePlayback = makePlayback
    }
    func restore(_ settings: YouTubeRestore) {
        let url = settings.url == "https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi" ? Self.defaultPlaylistURL : settings.url
        playlistID = YouTubeList.id(url) ?? "PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe"
        // Saved positions and permutations belong only to their original playlist.
        let mismatchedPlaylist = settings.shuffle.map { $0.playlistID != playlistID } ?? false
        index = mismatchedPlaylist ? 0 : settings.index
        second = mismatchedPlaylist ? 0 : settings.time
        if mismatchedPlaylist { queue = YouTubeQueue() }
        queue.setShuffle(settings.shuffleEnabled)
        state.currentTime = second
        if let saved = settings.shuffle, saved.playlistID == playlistID {
            queue.restore(saved)
        }
    }
    func handle(_ message: AudioRequest) {
        if message.requestId != nil { confirmationPending = true }
        trace("request", ["action": message.actionName, "requestID": message.requestId ?? -1])
        if let enabled = message.youtubeShuffleEnabled {
            queue.setShuffle(enabled)
            pendingList?.queue.setShuffle(enabled)
        }
        if message.action == .changePlaylist {
            changePlaylist(message.playlistURL)
            return
        }
        if message.action == .cancelPlaylist {
            cancelPlaylist()
            emit()
            return
        }
        if let volume = message.volume, volume.isFinite {
            state.volume = min(100, max(0, volume))
        }
        switch message.action {
        case .play, .connect:
            let requestedSession = message.sessionID ?? ""
            queue.beginSession(requestedSession)
            desiredPlaying = true
            deadline = Date().addingTimeInterval(18)
            if !playerAlive {
                attempts = 0
                skips = 0
                create()
            } else if ready {
                if queue.needsNext { advance() } else { playback.play(volume: state.commandVolume, completion: afterCommand()) }
            }
        case .pause, .stop:
            desiredPlaying = false
            if ready { playback.pause(completion: afterCommand()) }
            state.playing = false
            emit()
        case .next, .previous:
            guard ready else {
                emit()
                return
            }
            deadline = Date().addingTimeInterval(18)
            if message.action == .previous {
                select(queue.previousID())
            } else {
                advance()
            }
        case .volume: if ready { playback.setVolume(state.commandVolume, completion: afterCommand()) } else { emit() }
        case .status: if !playerAlive { emit() } else { poll(publishUnchanged: message.requestId != nil) }
        default: emit()
        }
    }
    private func cancelPlaylist() {
        changeDeadline?.invalidate()
        changeDeadline = nil
        pendingList?.onChange = nil
        pendingList?.destroy()
        pendingList = nil
        playlistError = ""
    }

    private func changePlaylist(_ url: String?) {
        cancelPlaylist()
        guard let url, let id = YouTubeList.id(url) else {
            playlistError = "Pega un enlace de vídeo o lista de YouTube."
            emit()
            return
        }
        guard id != playlistID else { emit(); return }
        guard let makePlayback else {
            playlistError = "No se pudo cargar la lista. Prueba de nuevo."
            emit()
            return
        }
        let candidate = YouTubeAudioController(playback: makePlayback())
        candidate.playlistID = id
        candidate.queue.setShuffle(queue.shuffleEnabled)
        pendingList = candidate
        candidate.onChange = { [weak self, weak candidate] _ in
            guard let self, let candidate, self.pendingList === candidate else { return }
            if candidate.state.playing {
                self.commitPlaylist(candidate)
            } else if !candidate.playerAlive || candidate.state.error == "No hay vídeos disponibles en esta lista." {
                self.failPlaylist()
            }
        }
        let timeout = Timer(timeInterval: candidate.playback.connectionTimeout + 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.failPlaylist() }
        }
        changeDeadline = timeout
        RunLoop.main.add(timeout, forMode: .common)
        emit()
        var request = AudioRequest(action: .play)
        request.volume = 0 // Validate playable media silently while the old player continues.
        request.sessionID = queue.sessionID
        candidate.handle(request)
    }

    private func failPlaylist() {
        cancelPlaylist()
        playlistError = "No se pudo cargar la lista. Comprueba que sea pública, tenga vídeos y haya conexión."
        emit()
    }

    private func commitPlaylist(_ candidate: YouTubeAudioController) {
        let wantedPlaying = desiredPlaying
        let volume = state.commandVolume
        changeDeadline?.invalidate()
        changeDeadline = nil
        candidate.onChange = nil
        candidate.timer?.invalidate()
        candidate.timer = nil
        generation += 1
        playback.stop()
        playback = candidate.playback
        playlistID = candidate.playlistID
        queue = candidate.queue
        index = candidate.index
        second = candidate.second
        state = candidate.state
        state.volume = volume
        desiredPlaying = wantedPlaying
        playerAlive = true
        ready = true
        polling = false
        resumePending = false
        attempts = 0
        skips = 0
        pendingList = nil
        playlistError = ""
        deadline = Date().addingTimeInterval(18)
        startPolling()
        state.playing = wantedPlaying
        if !wantedPlaying { playback.pause(completion: afterCommand()) }
        playback.setVolume(volume, completion: afterCommand())
        emit()
    }

    private func startPolling() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    func destroy() {
        cancelPlaylist()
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
        trace("create")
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
        startPolling()
        emit()
    }
    func afterCommand() -> YouTubeCommandReply {
        let token = generation
        return { [weak self] in
            guard let self, self.generation == token else { return }
            self.trace("command-complete")
            self.poll(publishUnchanged: true)
        }
    }
    private func poll(publishUnchanged: Bool = false) {
        guard playerAlive, !polling else { return }
        polling = true
        let token = generation
        playback.poll { [weak self] result, error in
            guard let self, self.generation == token else { return }
            self.polling = false
            self.trace("poll-result", ["playerState": result?.playerState ?? -1, "videoID": result?.videoID ?? "",
                                       "position": result?.currentTime ?? -1, "error": error?.localizedDescription ?? ""])
            guard error == nil, let info = result, info.ready else {
                if Date() > self.deadline { self.connectionFailed() }
                return
            }
            self.acceptPlayerSnapshot(info, publishUnchanged: publishUnchanged)

        }
    }
    private func acceptPlayerSnapshot(_ info: YouTubePlayerSnapshot, publishUnchanged: Bool) {
        let ids = info.playlist
        guard !ids.isEmpty else {
            if Date() > deadline { connectionFailed() }
            return
        }
        let previousPlaylist = queue.playlist
        queue.reconcile(ids)
        if ready && previousPlaylist != queue.playlist {
            if queue.playlist.contains(queue.currentID) {
                select(queue.currentID, at: second)
            } else {
                advance()
            }
            return
        }
        if !ready {
            ready = true
            state.connected = true
            state.error = ""
            if queue.needsNext || !ids.contains(queue.currentID) {
                advance()
            } else {
                select(queue.currentID, at: second)
            }
            return
        }
        let code = info.playerError
        if [100, 101, 150, 2, 5].contains(code) {
            skips += 1
            if skips <= queue.playlist.count {
                advance()
            } else {
                desiredPlaying = false
                playback.pause(completion: afterCommand())
                state.error = "No hay vídeos disponibles en esta lista."
                emit()
            }
            return
        }
        if !resumePending && (info.ended || info.playerState == 0) {
            advance()
            return
        }
        restorePositionOrUpdatePlayback(info, publishUnchanged: publishUnchanged)
    }

    private func restorePositionOrUpdatePlayback(_ info: YouTubePlayerSnapshot, publishUnchanged: Bool) {
        // Loading returns time 0 and sometimes index -1. Do not overwrite the saved
        // position until the requested recording is actually ready to seek.
        if resumePending {
            if [1, 2, 5].contains(info.playerState ?? -1), info.playlistIndex == index,
                !(info.videoID ?? "").isEmpty
            {
                trace("restore-seek", ["playing": desiredPlaying])
                resumePending = false
                playback.seek(second, playing: desiredPlaying, completion: afterCommand())
            } else if Date() > deadline {
                connectionFailed()
            }
            return
        }
        // Ignore the IFrame's automatic sequential transition; our selection owns order.
        guard info.videoID == queue.currentID else { return }
        updatePlayback(info, publishUnchanged: publishUnchanged)
    }

    private func updatePlayback(_ info: YouTubePlayerSnapshot, publishUnchanged: Bool) {
        let playing = info.playerState == 1
        if playing {
            queue.didPlay()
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
        state.currentTime = info.currentTime
        state.duration = info.duration
        state.volume = info.volume
        state.playlistTitle = info.playlistTitle
        state.trackName = info.trackName
        state.videoID = info.videoID
        state.playerState = info.playerState
        state.visibility = info.visibility
        state.muted = info.muted
        if let id = info.videoID, !id.isEmpty {
            state.videoURL = playlistID.hasPrefix("video:") ? YouTubeList.url(playlistID) : "https://www.youtube.com/watch?v=\(id)&list=\(playlistID)"
        }
        state.playing = playing && desiredPlaying
        if !desiredPlaying && playing { playback.pause(completion: afterCommand()) }
        index = max(0, info.playlistIndex ?? index)
        second = max(0, info.currentTime ?? second)
        emit(onlyIfChanged: !publishUnchanged)
    }

    private func advance() {
        guard let id = queue.next() else { return }
        select(id)
    }
    private func select(_ id: String, at time: Double = 0) {
        guard let target = queue.playlist.firstIndex(of: id) else { return }
        queue.select(id)
        index = target
        second = time
        resumePending = true
        deadline = Date().addingTimeInterval(18)
        state.currentTime = time
        state.playing = false
        state.videoID = id
        emit()
        playback.playAt(target, volume: state.commandVolume, playing: desiredPlaying, completion: afterCommand())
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


    private func emit(onlyIfChanged: Bool = false) {
        let value = snapshot
        let published = value as NSDictionary
        // Polls retain end/error detection, but unchanged state need not cross the bridge.
        // A request may share an in-flight periodic poll or have no command callback.
        // The next publication confirms it even if the player's state is unchanged.
        guard confirmationPending || !onlyIfChanged || lastPublished?.isEqual(published) != true else { return }
        confirmationPending = false
        lastPublished = published
        onChange?(value)
    }
}
