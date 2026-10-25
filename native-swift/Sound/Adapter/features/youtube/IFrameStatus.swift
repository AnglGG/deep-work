import Foundation
import WebKit

extension IFramePlayback {
    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let value = message.body as? [String: Any] else { return }
        receiveStatus(value, from: message.webView)
    }
    func receiveStatus(_ value: [String: Any], from source: WKWebView?) {
        guard let source, source === web || source === candidate else { return }
        if source === candidate {
            if let error = value["error"] as? String, !error.isEmpty {
                candidate?.stopLoading(); candidate = nil
                candidateHost?.contentView = nil; candidateHost = nil; state.loading = false; state.error = error; onChange?(); return
            }
            guard value["ready"] as? Bool == true,
                  !(value["playlist"] as? [String] ?? []).isEmpty || !(value["id"] as? String ?? "").isEmpty else { return }
            command("if(p){p.pauseVideo()}")
            web?.stopLoading(); webHost?.contentView = nil
            web = candidate; candidate = nil; webHost = candidateHost; candidateHost = nil
            state.sourceURL = pendingURL
            state.playlistTitle = pendingTitle
            singleVideo = pendingURL.contains("/watch?")
            command("if(p){p.setVolume(\(volumeValue))}")
        }
        guard source === web else { return }
        state.connected = value["ready"] as? Bool ?? false
        state.loading = !state.connected
        state.playing = value["playing"] as? Bool ?? false
        state.currentTime = finite(value["time"])
        state.duration = finite(value["duration"])
        state.trackID = value["id"] as? String ?? ""
        state.title = value["title"] as? String ?? ""
        state.playlist = value["playlist"] as? [String] ?? []
        if state.playlist.isEmpty, !state.trackID.isEmpty { state.playlist = [state.trackID] }
        state.loading = candidate != nil || !state.connected || state.playlist.isEmpty
        state.ended = value["ended"] as? Bool ?? false
        state.errorCode = value["errorCode"] as? Int ?? 0
        state.error = value["error"] as? String ?? ""
        onChange?()
    }
    func finite(_ value: Any?) -> Double {
        guard let value = value as? Double, value.isFinite else { return 0 }
        return max(0, value)
    }
    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === web || webView === candidate else { return }
        if webView === candidate {
            candidate = nil; candidateHost?.contentView = nil; candidateHost = nil
            webView.stopLoading()
        }
        state.loading = candidate != nil; state.error = error.localizedDescription; onChange?()
    }
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === web || webView === candidate else { return }
        if webView === candidate {
            candidate = nil; candidateHost?.contentView = nil; candidateHost = nil
            webView.stopLoading()
        } else {
            state.playing = false; state.connected = false
        }
        state.loading = candidate != nil
        state.error = "El reproductor de YouTube se ha interrumpido."; onChange?()
    }
}
