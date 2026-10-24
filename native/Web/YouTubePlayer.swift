import AppKit
import WebKit

/// Owns only Deep Work's invisible player; never controls another app.
@MainActor
final class YouTubePlayer: NSObject, WKNavigationDelegate, YouTubePlayback {
    private let stub: String?
    private var web: WKWebView?
    private var window: NSWindow?
    private var titleTask: URLSessionDataTask?
    private var playlistTitle = ""
    private var singleVideoID: String?
    private var loadToken = UUID()
    var connectionUnavailable = false
    private var failed = false
    var onDiagnostic: (([String: Any]) -> Void)?

    init(embeddedAPI: String?) {
        stub = embeddedAPI
    }

    var acceptsEmbeddedCommands: Bool { stub != nil }

    var connectionTimeout: TimeInterval { stub == nil ? 18 : 2 }

    private func command(_ script: String, completion: @escaping YouTubeCommandReply) {
        onDiagnostic?(["event": "command", "uptime": ProcessInfo.processInfo.systemUptime, "script": script])
        web?.evaluateJavaScript(script) { [weak self] _, error in
            self?.onDiagnostic?(["event": "command-result", "uptime": ProcessInfo.processInfo.systemUptime,
                                "script": script, "error": error?.localizedDescription ?? ""])
            completion()
        }
    }

    func play(volume: Double, completion: @escaping YouTubeCommandReply) {
        command("player.setVolume(\(volume));player.playVideo()", completion: completion)
    }

    func playAt(_ index: Int, volume: Double, playing: Bool, completion: @escaping YouTubeCommandReply) {
        command("playerError=0;playerEnded=false;player.setVolume(\(volume));\(singleVideoID == nil ? "player.playVideoAt(\(index))" : "player.playVideo()");\(playing ? "" : "player.pauseVideo();")", completion: completion)
    }

    func seek(_ second: Double, playing: Bool, completion: @escaping YouTubeCommandReply) {
        command("player.seekTo(\(second),true);\(playing ? "player.playVideo()" : "player.pauseVideo()")", completion: completion)
    }

    func pause(completion: @escaping YouTubeCommandReply) {
        command("player.pauseVideo()", completion: completion)
    }

    func setVolume(_ volume: Double, completion: @escaping YouTubeCommandReply) {
        command("player.setVolume(\(volume))", completion: completion)
    }

    func poll(completion: @escaping @MainActor @Sendable (YouTubePlayerSnapshot?, Error?) -> Void) {
        if failed { completion(nil, URLError(.cannotConnectToHost)); return }
        // Single-video list/index come from the selection below, not the IFrame queue.
        web?.evaluateJavaScript(
            """
            (function(){if(!window.ready)return {ready:false};var singleVideo=\(singleVideoID != nil),d=player.getVideoData()||{},e=playerError,ended=playerEnded;playerError=0;playerEnded=false;
            return {ready:true,playerState:player.getPlayerState(),currentTime:player.getCurrentTime(),duration:player.getDuration(),
            playlist:singleVideo?[]:player.getPlaylist()||[d.video_id].filter(Boolean),ended:ended,playlistIndex:singleVideo?0:player.getPlaylistIndex(),volume:player.getVolume(),muted:player.isMuted(),trackName:d.title||'',videoID:d.video_id||'',playerError:e,visibility:document.visibilityState};})()
            """
        ) { value, error in
            var info = (value as? [String: Any]).map(YouTubePlayerSnapshot.init)
            info?.playlistTitle = self.playlistTitle
            if let id = self.singleVideoID { info?.playlist = [id]; info?.playlistIndex = 0 }
            completion(info, error)
        }
    }

    /// Available only for the embedded IFrame adapter; production playback uses domain verbs.
    func embeddedCommand(_ script: String, completion: @escaping YouTubeCommandReply) {
        guard acceptsEmbeddedCommands else { return }
        command(script, completion: completion)
    }

    func load(_ playlistID: String) {
        singleVideoID = playlistID.hasPrefix("video:") ? String(playlistID.dropFirst(6)) : nil
        failed = false
        titleTask?.cancel()
        playlistTitle = ""
        loadToken = UUID()
        if stub == nil && singleVideoID == nil { loadTitle(playlistID, token: loadToken) }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 320, height: 200), configuration: config)
        view.navigationDelegate = self
        web = view
        let host = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.alphaValue = 0
        host.ignoresMouseEvents = true
        host.contentView = view
        window = host
        host.orderFrontRegardless()
        let api =
            stub.map { "<script>\(connectionUnavailable ? "" : $0)</script>" }
            ?? "<script src='https://www.youtube.com/iframe_api'></script>"
        let policy =
            stub == nil
            ? ""
            : "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'\">"
        let selection = singleVideoID.map { "videoId:'\($0)'," } ?? ""
        let listVars = singleVideoID == nil ? "listType:'playlist',list:'\(playlistID)'," : ""
        let html = """
            <!doctype html><html><head>\(policy)</head><body><div id="p"></div><script>
            var player,ready=false,playerError=0,playerEnded=false;
            function onYouTubeIframeAPIReady(){player=new YT.Player('p',{width:320,height:200,
            \(selection)playerVars:{\(listVars)autoplay:0,playsinline:1,origin:'https://deepwork.local'},
            events:{onReady:function(){ready=true;},onError:function(e){playerError=e.data;},onStateChange:function(e){if(e.data===0)playerEnded=true;}}});}
            </script>\(api)</body></html>
            """
        view.loadHTMLString(html, baseURL: URL(string: "https://deepwork.local/"))

    }

    private func loadTitle(_ id: String, token: UUID) {
        guard let url = URL(string: YouTubeList.url(id)) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        titleTask = URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let data, data.count < 4_000_000, (response as? HTTPURLResponse)?.statusCode == 200,
                let html = String(data: data, encoding: .utf8), let title = YouTubeList.title(in: html) else { return }
            Task { @MainActor in
                guard let self, self.loadToken == token else { return }
                self.playlistTitle = title
            }
        }
        titleTask?.resume()
    }

    func stop() {
        loadToken = UUID()
        titleTask?.cancel()
        titleTask = nil
        web?.stopLoading()
        web?.navigationDelegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        web = nil
        window = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed = true
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failed = true
    }
}
