import AppKit
import WebKit
import OSLog

@MainActor
final class WebBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private static let logger = Logger(subsystem: "DeepWork", category: "Storage")
    let webView: WKWebView
    private let audio: LocalAudioController
    private let youtube: YouTubeAudioController
    private let calendar: any CalendarHandling
    private let stateStore: StateStore
    private let hapticsEnabled: Bool
    private var usingYouTube = false
    private var audioRequestID = 0
    private var phase = "ready"
    private var clockTimer: Timer?
    var onImportRequest: () -> Void = {}
    var onStatus: (NativeStatus) -> Void = { _ in }
    var onLoaded: (() -> Void)?

    init(
        audio: LocalAudioController, youtube: YouTubeAudioController, calendar: any CalendarHandling,
        stateStore: StateStore, stateJSON: String?, hapticsEnabled: Bool = true
    ) {
        self.hapticsEnabled = hapticsEnabled
        self.audio = audio
        self.youtube = youtube
        self.calendar = calendar
        self.stateStore = stateStore
        let controller = WKUserContentController()
        if let json = stateJSON {
            controller.addUserScript(
                WKUserScript(
                    source: "window.__NATIVE_STATE__ = \(json);", injectionTime: .atDocumentStart,
                    forMainFrameOnly: true))
        }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: "deepwork")
        config.userContentController = controller
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        for channel in BridgeChannel.allCases { controller.add(self, name: channel.rawValue) }
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        audio.onChange = { [weak self] _ in
            guard let self, !self.usingYouTube else { return }
            self.publishAudio()
        }
        youtube.onChange = { [weak self] _ in
            guard let self else { return }
            if self.usingYouTube { self.publishAudio() }
        }

    }

    func pause(_ reason: String) {
        let at = Date().timeIntervalSince1970 * 1000
        webView.evaluateJavaScript("window.nativePause?.('\(reason)',\(at))", completionHandler: nil)
    }

    func tick() {
        webView.evaluateJavaScript("window.deepWork?.tick()", completionHandler: nil)
    }

    func exportText(completion: @escaping (String) -> Void) {
        webView.evaluateJavaScript("window.deepWork?.exportText()") { result, _ in
            guard let text = result as? String else { return }
            completion(text)
        }
    }

    func prepareForTermination(completion: @escaping () -> Void) {
        webView.evaluateJavaScript("window.nativePause?.('close'); window.deepWork?.checkpoint();") {
            [weak self] _, _ in
            // Persist synchronously before acknowledging termination to macOS.
            self?.webView.evaluateJavaScript("JSON.stringify(window.deepWork?.state)") { [weak self] result, _ in
                if let text = result as? String {
                    do { try self?.stateStore.write(text) } catch {
                        Self.logger.error("Failed to persist state before termination: \(error.localizedDescription, privacy: .public)")
                        self?.webView.evaluateJavaScript(
                            "window.dispatchEvent(new CustomEvent('storage-result',{detail:true}))", completionHandler: nil)
                    }
                }
                completion()
            }
        }
    }

    func callWeb(_ method: String, value: Any) {
        guard JSONSerialization.isValidJSONObject([value]),
            let data = try? JSONSerialization.data(withJSONObject: [value]),
            let json = String(data: data, encoding: .utf8)
        else { return }
        webView.evaluateJavaScript("window.deepWork?.\(method)(...\(json))", completionHandler: nil)
    }
    func publishAudio() {
        var info = usingYouTube ? youtube.snapshot : audio.snapshot
        info[StateKey.requestId.rawValue] = audioRequestID
        callWeb("audioStatus", value: info)
    }
    func handleAudio(_ request: AudioRequest) {
        if request.sound == "youtube" {
            if !usingYouTube { audio.handle(AudioRequest(action: .pause)) }
            usingYouTube = true
            youtube.handle(request)
        } else {
            if usingYouTube {
                usingYouTube = false
                youtube.destroy()
            }
            audio.handle(request)
        }
    }
    func importMusic(_ urls: [URL]) {
        do {
            let result = try audio.importFiles(urls)
            if let id = result.imported.first {
                callWeb(
                    "musicImported",
                    value: [
                        StateKey.trackID.rawValue: id,
                        "message": result.rejected.isEmpty
                            ? "Música añadida al Mac." : "Música añadida. Algunos archivos no se pudieron leer.",
                    ])
            }
        } catch {
            var info = audio.snapshot
            info[StateKey.error.rawValue] = "No se ha podido añadir la música. Elige archivos MP3, M4A o WAV sin protección."
            callWeb("audioStatus", value: info)
        }
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        if message.name == BridgeChannel.haptic.rawValue {
            guard hapticsEnabled, phase != "running", phase != "paused", let request = HapticRequest(message.body) else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(
                request.kind == .detent ? .levelChange : .alignment, performanceTime: .now)
            return
        }
        if message.name == BridgeChannel.calendar.rawValue, let request = message.body as? [String: Any] {
            calendar.handle(request) { [weak self] result in
                var response = result
                response[StateKey.requestId.rawValue] = request[StateKey.requestId.rawValue]
                self?.callWeb("calendarResult", value: response)
            }
            return
        }
        if message.name == BridgeChannel.audio.rawValue, let body = message.body as? [String: Any] {
            let request = AudioRequest(body)
            audioRequestID = request.requestId ?? audioRequestID
            if request.action == .import { onImportRequest() } else { handleAudio(request) }
            return
        }
        if message.name == BridgeChannel.store.rawValue, let text = message.body as? String {
            var failed = false
            do { try stateStore.write(text) } catch { failed = true }
            // Store messages and their acknowledgements retain FIFO order in this web view.
            webView.evaluateJavaScript(
                "window.dispatchEvent(new CustomEvent('storage-result',{detail:\(failed)}))", completionHandler: nil)
        } else if message.name == BridgeChannel.status.rawValue, let info = message.body as? [String: Any] {
            let status = NativeStatus(info)
            phase = status.phase
            onStatus(status)
        }
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url, let resources = Bundle.main.resourceURL else {
            decisionHandler(.cancel)
            return
        }
        let bundledFile = url.isFileURL && url.standardizedFileURL.path.hasPrefix(resources.path + "/")
        let bundledModule = url.scheme == "deepwork" && url.host == "app"
        decisionHandler(bundledFile || bundledModule ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        startClock()
        onLoaded?()
    }
    private func startClock() {
        // WebKit can throttle JavaScript timers when its window is occluded.
        // A macOS timer also drives the clock so menu-bar time stays current.
        clockTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.usingYouTube {
                    if self.youtube.snapshot[StateKey.connected.rawValue] as? Bool == true { self.youtube.handle(AudioRequest(action: .status)) }
                } else {
                    self.publishAudio()
                }
                guard self.phase == "running" else { return }
                self.webView.evaluateJavaScript("window.deepWork?.tick()", completionHandler: nil)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

}
