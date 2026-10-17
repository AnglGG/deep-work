import AppKit
import WebKit

/// Owns only Deep Work's invisible player; never controls another app.
@MainActor
final class YouTubeAudioController: NSObject, WKNavigationDelegate {
    static let defaultPlaylistURL = "https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi"
    private var playlistID = "PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi"
    private let stub: String?
    private var web: WKWebView?
    private var window: NSWindow?
    private var timer: Timer?
    private var desiredPlaying = false
    private var ready = false
    private var polling = false
    private var generation = 0
    private var attempts = 0
    private var resumePending = false
    private var offlineFixture = false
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
    private var state: [String: Any] = ["playing":false,"connected":false,"engine":"youtube","sound":"youtube","volume":20.0,"currentTime":0.0,"duration":0.0,"trackName":"","videoID":"","videoURL":"","tracks":[],"trackID":"","error":"","needsPermission":false]
    var onChange: (([String: Any]) -> Void)?
    var snapshot: [String: Any] {
        var value = state
        value["playlistIndex"] = index; value["resumeTime"] = second
        value["shuffle"] = ["playlistID":playlistID,"bag":bag,"cursor":cursor,"currentID":currentID,
                            "lastPlayedID":lastPlayedID,"sessionID":sessionID,"history":history,"needsNext":needsNext]
        value["webViewAlive"] = web != nil; value["loadAttempts"] = attempts
        return value
    }
    var isBusy: Bool { web != nil && !ready }
    init(stub: String? = nil) { self.stub = stub }
    func restore(_ settings: [String: Any]) {
        index = max(0, settings["youtubeIndex"] as? Int ?? 0)
        second = max(0, (settings["youtubeTime"] as? NSNumber)?.doubleValue ?? 0)
        state["currentTime"] = second
        if let saved = settings["youtubeShuffle"] as? [String:Any], saved["playlistID"] as? String == playlistID {
            bag = saved["bag"] as? [String] ?? []
            // Ignore malformed persisted permutations rather than repeat IDs.
            if Set(bag).count != bag.count { bag = [] }
            cursor = min(bag.count, max(0, saved["cursor"] as? Int ?? 0))
            currentID = saved["currentID"] as? String ?? ""
            lastPlayedID = saved["lastPlayedID"] as? String ?? ""
            sessionID = saved["sessionID"] as? String ?? ""
            history = saved["history"] as? [String] ?? []
            needsNext = saved["needsNext"] as? Bool ?? false
        }
    }
    func handle(_ message: [String: Any]) {
        let action = message["action"] as? String ?? "status"
        if let url = message["playlistURL"] as? String,
           let parts = URLComponents(string: url), parts.scheme == "https",
           ["youtube.com","www.youtube.com"].contains(parts.host ?? ""),
           let id = parts.queryItems?.first(where: { $0.name == "list" })?.value,
           id.range(of: "^[A-Za-z0-9_-]{10,100}$", options: .regularExpression) != nil, id != playlistID {
            destroy(); playlistID = id; index = 0; second = 0
            playlist = []; bag = []; cursor = 0; currentID = ""; lastPlayedID = ""; history = []; sessionID = ""
        }
        if let volume = message["volume"] as? NSNumber, volume.doubleValue.isFinite {
            state["volume"] = min(100, max(0, volume.doubleValue))
        }
        switch action {
        case "play", "connect":
            let requestedSession = message["sessionID"] as? String ?? ""
            if requestedSession != sessionID {
                sessionID = requestedSession; history = []; needsNext = true
            } else if currentID.isEmpty { needsNext = true }
            desiredPlaying = true; deadline = Date().addingTimeInterval(18)
            if web == nil { attempts = 0; skips = 0; create() }
            else if ready {
                if needsNext { advance() }
                else { run("player.setVolume(\(state["volume"]!));player.playVideo()") }
            }
        case "pause", "stop":
            desiredPlaying = false
            if ready { run("player.pauseVideo()") }
            state["playing"] = false; emit()
        case "next", "previous":
            guard ready else { emit(); return }
            deadline = Date().addingTimeInterval(18)
            if action == "previous" {
                if history.last == currentID && history.count > 1 { history.removeLast() }
                select(history.last ?? currentID)
            } else { advance() }
        case "volume": if ready { run("player.setVolume(\(state["volume"]!))") } else { emit() }
        case "status": if web == nil { emit() } else { poll() }
        default: emit()
        }
    }
    func destroy() {
        generation += 1; desiredPlaying = false; ready = false; polling = false
        timer?.invalidate(); timer = nil
        web?.stopLoading(); web?.navigationDelegate = nil
        window?.orderOut(nil); window?.contentView = nil; window?.close()
        web = nil; window = nil
        state["playing"] = false; state["connected"] = false; emit()
    }
    private func create() {
        generation += 1; ready = false; polling = false; resumePending = true
        state["connected"] = false; state["playing"] = false; state["error"] = "Conectando con YouTube…"
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: NSRect(x:0,y:0,width:320,height:200), configuration: config)
        view.navigationDelegate = self; web = view
        let host = NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:320,height:200),styleMask:[.borderless],backing:.buffered,defer:false)
        host.isReleasedWhenClosed = false; host.alphaValue = 0; host.ignoresMouseEvents = true
        host.contentView = view; window = host; host.orderFrontRegardless()
        let api = stub.map { "<script>\(offlineFixture ? "" : $0)</script>" } ?? "<script src='https://www.youtube.com/iframe_api'></script>"
        let policy = stub == nil ? "" : "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'\">"
        let html = """
        <!doctype html><html><head>\(policy)</head><body><div id="p"></div><script>
        var player,ready=false,playerError=0,playerEnded=false;
        function onYouTubeIframeAPIReady(){player=new YT.Player('p',{width:320,height:200,
        playerVars:{listType:'playlist',list:'\(playlistID)',autoplay:0,playsinline:1,origin:'https://deepwork.local'},
        events:{onReady:function(){ready=true;},onError:function(e){playerError=e.data;},onStateChange:function(e){if(e.data===0)playerEnded=true;}}});}
        </script>\(api)</body></html>
        """
        deadline = Date().addingTimeInterval(stub == nil ? 18 : 2)
        view.loadHTMLString(html, baseURL: URL(string:"https://deepwork.local/"))
        timer?.invalidate()
        let t = Timer(timeInterval:0.5,repeats:true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        timer = t; RunLoop.main.add(t,forMode:.common); emit()
    }
    private func run(_ js: String) {
        let token = generation
        web?.evaluateJavaScript(js) { [weak self] _, _ in
            guard let self, self.generation == token else { return }; self.poll()
        }
    }
    private func poll() {
        guard let web, !polling else { return }
        polling = true; let token = generation
        web.evaluateJavaScript("""
        (function(){if(!window.ready)return {ready:false};var d=player.getVideoData()||{},e=playerError,ended=playerEnded;playerError=0;playerEnded=false;
        return {ready:true,playerState:player.getPlayerState(),currentTime:player.getCurrentTime(),duration:player.getDuration(),
        playlist:player.getPlaylist()||[],ended:ended,playlistIndex:player.getPlaylistIndex(),volume:player.getVolume(),muted:player.isMuted(),trackName:d.title||'',videoID:d.video_id||'',playerError:e,visibility:document.visibilityState};})()
        """) { [weak self] result, error in
            guard let self, self.generation == token else { return }
            self.polling = false
            guard error == nil, let info = result as? [String:Any], info["ready"] as? Bool == true else {
                if Date() > self.deadline { self.loadFailed() }; return
            }
            let ids = info["playlist"] as? [String] ?? []
            guard !ids.isEmpty else { if Date() > self.deadline { self.loadFailed() }; return }
            let previousPlaylist = self.playlist
            self.reconcile(ids)
            if self.ready && previousPlaylist != self.playlist {
                if self.playlist.contains(self.currentID) { self.select(self.currentID, at: self.second) }
                else { self.advance() }
                return
            }
            if !self.ready {
                self.ready = true; self.state["connected"] = true; self.state["error"] = ""
                if self.needsNext || !ids.contains(self.currentID) { self.advance() }
                else { self.select(self.currentID, at: self.second) }
                return
            }
            let code = info["playerError"] as? Int ?? 0
            if [100,101,150,2,5].contains(code) {
                self.skips += 1
                if self.skips <= self.playlist.count { self.advance() }
                else { self.desiredPlaying = false; self.run("player.pauseVideo()"); self.state["error"] = "No hay vídeos disponibles en esta lista."; self.emit() }
                return
            }
            if !self.resumePending && (info["ended"] as? Bool == true || info["playerState"] as? Int == 0) {
                self.advance(); return
            }
            // Loading returns time 0 and sometimes index -1. Do not overwrite the saved
            // position until the requested recording is actually ready to seek.
            if self.resumePending {
                if [1,2,5].contains(info["playerState"] as? Int ?? -1), info["playlistIndex"] as? Int == self.index,
                   !(info["videoID"] as? String ?? "").isEmpty {
                    self.resumePending = false
                    self.run("player.seekTo(\(self.second),true);\(self.desiredPlaying ? "player.playVideo()" : "player.pauseVideo()")")
                } else if Date() > self.deadline { self.loadFailed() }
                return
            }
            // Ignore the IFrame's automatic sequential transition; our selection owns order.
            guard info["videoID"] as? String == self.currentID else { return }
            let playing = info["playerState"] as? Int == 1
            if playing {
                self.lastPlayedID = self.currentID
                if self.history.last != self.currentID { self.history.append(self.currentID) }
            }
            if playing { self.skips = 0; self.state["error"] = "" }
            if self.desiredPlaying && !playing && Date() > self.deadline { self.loadFailed(); return }
            if playing { self.deadline = Date().addingTimeInterval(18) }
            for key in ["currentTime","duration","volume","trackName","videoID","playerState","visibility","muted"] { self.state[key] = info[key] }
            if let id = info["videoID"] as? String, !id.isEmpty { self.state["videoURL"] = "https://www.youtube.com/watch?v=\(id)&list=\(self.playlistID)" }
            self.state["playing"] = playing && self.desiredPlaying
            if !self.desiredPlaying && playing { self.run("player.pauseVideo()") }
            self.index = max(0, info["playlistIndex"] as? Int ?? self.index)
            self.second = max(0,(info["currentTime"] as? NSNumber)?.doubleValue ?? self.second)
            self.emit()
        }
    }
    private func reconcile(_ ids: [String]) {
        let unique = ids.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        playlist = unique
        let existing = Set(unique)
        let consumed = bag.prefix(cursor).filter { existing.contains($0) }
        let remaining = bag.dropFirst(cursor).filter { existing.contains($0) }
        let added = unique.filter { !bag.contains($0) }.shuffled()
        bag = consumed + remaining + added; cursor = consumed.count
        history = history.filter { existing.contains($0) }
    }
    private func advance() {
        guard !playlist.isEmpty else { return }
        if cursor >= bag.count {
            bag = playlist.shuffled(); cursor = 0
        }
        // Includes previews and returning through history at the end of a cycle.
        if bag.count - cursor > 1 && bag[cursor] == lastPlayedID,
           let other = (cursor + 1..<bag.count).first(where: { bag[$0] != lastPlayedID }) {
            bag.swapAt(cursor, other)
        }
        // History can revisit the sole remaining ID from an earlier cycle.
        // It has then already sounded: consume it before refilling, never repeat it.
        if playlist.count > 1 && cursor == bag.count - 1 && bag[cursor] == lastPlayedID {
            cursor += 1; advance(); return
        }
        let id = bag[cursor]; cursor += 1; needsNext = false
        select(id)
    }
    private func select(_ id: String, at time: Double = 0) {
        guard let target = playlist.firstIndex(of: id) else { return }
        currentID = id; index = target; second = time; resumePending = true
        deadline = Date().addingTimeInterval(18)
        state["currentTime"] = time; state["playing"] = false
        state["videoID"] = id
        emit()
        run("playerError=0;playerEnded=false;player.setVolume(\(state["volume"]!));player.playVideoAt(\(target));\(desiredPlaying ? "" : "player.pauseVideo();")")
    }
    private func loadFailed() {
        let retry = desiredPlaying && attempts < 2
        let savedAttempts = attempts + 1
        destroy(); attempts = savedAttempts
        state["error"] = "Sin conexión con YouTube"; emit()
        if retry {
            desiredPlaying = true; let token = generation
            DispatchQueue.main.asyncAfter(deadline:.now() + 2) { [weak self] in
                guard let self, self.generation == token, self.desiredPlaying else { return }; self.create()
            }
        }
    }
    func injectVerification(_ js: String) {
        guard stub != nil else { return }
        if js == "offline" { offlineFixture = true; loadFailed() }
        else if js == "online" { offlineFixture = false }
        else { run(js) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { loadFailed() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadFailed() }
    private func emit() { onChange?(snapshot) }
}
