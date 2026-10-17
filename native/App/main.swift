import AppKit
import WebKit
import UniformTypeIdentifiers

// Bundle resources share an origin so WKWebView can load ES module imports.
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.host == "app",
              let root = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true) else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let file = root.appendingPathComponent(url.path).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/") else {
            urlSchemeTask.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }
        do {
            let data = try Data(contentsOf: file)
            let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "svg": "image/svg+xml"]
            let response = URLResponse(url: url, mimeType: types[file.pathExtension] ?? "application/octet-stream", expectedContentLength: data.count, textEncodingName: "utf-8")
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var statusItem: NSStatusItem!
    var audio: LocalAudioController!
    var calendar: CalendarController!
    var youtube: YouTubeAudioController!
    var usingYouTube = false
    var audioRequestID = 0
    var notch: NotchController?
    var notchMenuItem: NSMenuItem?
    var activity: NSObjectProtocol?
    var sleepObserver: NSObjectProtocol?
    var lastPhase = "ready"
    var clockTimer: Timer?
    let options: RuntimeOptions
    let verification: VerificationController?
    let stateURL: URL

    override init() {
        let runtime = NativeRuntime(arguments: CommandLine.arguments)
        options = runtime.options
        verification = runtime.verification
        stateURL = options.stateDirectory.appendingPathComponent("state.json")
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if NativeRuntime.runStandaloneMode(arguments: CommandLine.arguments) { return }
        NSApp.setActivationPolicy(options.activationPolicy)
        makeMenu()
        calendar = CalendarController(fakeURL: options.calendarFixtureURL)
        audio = LocalAudioController(directory: stateURL.deletingLastPathComponent().appendingPathComponent("Audio", isDirectory: true), bundledDirectory: Bundle.main.resourceURL?.appendingPathComponent("music", isDirectory: true), outputMuted: options.outputMuted)
        youtube = YouTubeAudioController(stub: options.youtubeStub)
        if let data = try? Data(contentsOf: stateURL), let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let settings = saved["settings"] as? [String: Any] { youtube.restore(settings) }
        audio.onChange = { [weak self] _ in
            guard let self, !self.usingYouTube else { return }
            self.publishAudio()
        }
        youtube.onChange = { [weak self] info in
            guard let self else { return }
            if self.usingYouTube { self.publishAudio() }
        }

        let controller = WKUserContentController()
        for name in ["store", "status", "audio", "calendar"] { controller.add(self, name: name) }
        if verification != nil { controller.add(self, name: "verifyLifecycle") }
        if FileManager.default.fileExists(atPath: stateURL.path) {
            do {
                let data = try Data(contentsOf: stateURL)
                _ = try JSONSerialization.jsonObject(with: data)
                let json = String(decoding: data, as: UTF8.self)
                controller.addUserScript(WKUserScript(source: "window.__NATIVE_STATE__ = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            } catch {
                // Preserve the original file. Never silently overwrite a damaged history.
                let backup = stateURL.deletingLastPathComponent().appendingPathComponent("state-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.copyItem(at: stateURL, to: backup)
                let alert = NSAlert(); alert.messageText = "No se ha podido leer el historial"
                alert.informativeText = "Se ha conservado una copia del archivo original en Deep Work, dentro de Application Support. La app empezará con un historial vacío."
                verification?.stateUnreadable(error)
                alert.runModal()
            }
        }
        // Verification captures a hidden window, where CSS motion never advances.
        verification?.configure(controller)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: "deepwork")
        config.userContentController = controller
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Deep Work"
        window.appearance = options.appearance
        window.minSize = NSSize(width: 420, height: 520)
        window.contentView = webView
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(calibratedWhite: 0.067, alpha: 1) : NSColor(calibratedWhite: 0.98, alpha: 1) }
        window.setFrameAutosaveName(options.frameAutosaveName)
        window.center()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.isVisible = options.statusItemVisible
        statusItem.button?.title = "◒"
        statusItem.button?.toolTip = "Deep Work"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(showWindow)
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        if options.notchEnabled {
            notch = NotchController { [weak self] action in self?.notchAction(action) }
            notchMenuItem?.state = notch?.enabled == true ? .on : .off
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause("sleep") }
        }
        webView.load(URLRequest(url: URL(string: "deepwork://app/index.html")!))
        showWindow()
    }

    func makeMenu() {
        let bar = NSMenu()
        let item = NSMenuItem(); bar.addItem(item)
        let menu = NSMenu(); item.submenu = menu
        menu.addItem(withTitle: "Acerca de Deep Work", action: #selector(about), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Mostrar Deep Work", action: #selector(showWindow), keyEquivalent: "0")
        menu.addItem(withTitle: "Pausar sesión", action: #selector(pauseFromMenu), keyEquivalent: "p")
        let notchItem = menu.addItem(withTitle: "Contador en el notch", action: #selector(toggleNotch), keyEquivalent: "")
        notchMenuItem = notchItem
        menu.addItem(.separator())
        menu.addItem(withTitle: "Exportar historial…", action: #selector(exportHistory), keyEquivalent: "e")
        menu.addItem(withTitle: "Créditos de la música…", action: #selector(musicCredits), keyEquivalent: "")
        menu.addItem(withTitle: "Abrir carpeta de datos", action: #selector(revealData), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Ocultar Deep Work", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        menu.addItem(withTitle: "Salir de Deep Work", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem(); bar.addItem(editItem)
        let edit = NSMenu(title: "Edición"); editItem.submenu = edit
        for (title, action, key) in [("Deshacer", "undo:", "z"), ("Cortar", "cut:", "x"), ("Copiar", "copy:", "c"), ("Pegar", "paste:", "v"), ("Seleccionar todo", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        NSApp.mainMenu = bar
    }
    @objc func showWindow() {
        guard options.windowPresentationAllowed else { return }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func pauseFromMenu() { pause("manual") }
    @objc func toggleNotch() {
        guard let notch else { return }
        notch.enabled.toggle()
        notchMenuItem?.state = notch.enabled ? .on : .off
    }
    func notchAction(_ action: String) {
        if action == "open" { showWindow(); return }
        callWeb("command", value: action)
        if action == "finish" { showWindow() }
    }
    func callWeb(_ method: String, value: Any) {
        guard JSONSerialization.isValidJSONObject([value]), let data = try? JSONSerialization.data(withJSONObject: [value]), let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.deepWork?.\(method)(...\(json))", completionHandler: nil)
    }
    func publishAudio() {
        guard let audio else { return }
        var info = usingYouTube ? youtube.snapshot : audio.snapshot
        info["requestId"] = audioRequestID
        callWeb("audioStatus", value: info)
    }
    func handleAudio(_ request: [String: Any]) {
        if request["sound"] as? String == "youtube" {
            if !usingYouTube { audio.handle(["action": "pause"]) }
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
                callWeb("musicImported", value: ["trackID": id, "message": result.rejected.isEmpty ? "Música añadida al Mac." : "Música añadida. Algunos archivos no se pudieron leer."])
            }
        } catch {
            var info = audio.snapshot; info["error"] = "No se ha podido añadir la música. Elige archivos MP3, M4A o WAV sin protección."
            callWeb("audioStatus", value: info)
        }
    }
    func chooseMusicFiles() {
        guard options.filePanelsAllowed else { return }
        showWindow()
        let panel = NSOpenPanel()
        panel.title = "Añadir música para concentrarte"
        panel.prompt = "Añadir"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.importMusic(panel.urls) }
        }
    }
    @objc func exportHistory() {
        webView?.evaluateJavaScript("window.deepWork?.exportText()") { [weak self] result, _ in
            guard let self, let text = result as? String else { return }
            self.showWindow()
            let panel = NSSavePanel(); panel.nameFieldStringValue = "deep-work-historial.json"
            panel.beginSheetModal(for: self.window) { response in
                if response == .OK, let url = panel.url {
                    do { try text.write(to: url, atomically: true, encoding: .utf8) }
                    catch { NSAlert(error: error).beginSheetModal(for: self.window) }
                }
            }
        }
    }
    @objc func revealData() { NSWorkspace.shared.open(stateURL.deletingLastPathComponent()) }
    @objc func musicCredits() {
        showWindow()
        let url = Bundle.main.resourceURL?.appendingPathComponent("music/manifest.json")
        let tracks = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: String]] ?? []
        let text = tracks.map { track in
            let license = track["license"] ?? ""
            let link = license == "CC BY 3.0" ? "https://creativecommons.org/licenses/by/3.0/" : "https://creativecommons.org/licenses/by/4.0/"
            return [track["title"] ?? "", track["artist"] ?? "", license + " · " + link, track["source"] ?? ""].joined(separator: "\n")
        }.joined(separator: "\n\n")
        let alert = NSAlert(); alert.messageText = "Música incluida"
        alert.informativeText = text + "\n\nConvertida de Ogg a MP3 para reproducción local."
        alert.beginSheetModal(for: window)
    }
    @objc func about() {
        let alert = NSAlert(); alert.messageText = "Deep Work"
        alert.informativeText = "Sesiones de trabajo profundo con sonido y registro local.\n⌘ ↵ para empezar, pausar o continuar.\n\nTus datos permanecen en este Mac."
        alert.runModal()
    }
    func pause(_ reason: String) {
        let at = Date().timeIntervalSince1970 * 1000
        webView?.evaluateJavaScript("window.nativePause?.('\(reason)',\(at))", completionHandler: nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { pause("close"); sender.orderOut(nil); return false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }
    func applicationDidBecomeActive(_ notification: Notification) {
        verification?.becameActive = true
        webView?.evaluateJavaScript("window.deepWork?.tick()", completionHandler: nil)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard webView != nil else { return .terminateNow }
        webView.evaluateJavaScript("window.nativePause?.('close'); window.deepWork?.checkpoint();") { [weak self] _, _ in
            // The file is saved synchronously by the bridge before termination is acknowledged.
            self?.webView.evaluateJavaScript("JSON.stringify(window.deepWork?.state)") { [weak self] result, _ in
                if let text = result as? String { try? self?.writeState(text) }
                self?.finishTermination(deadline: Date().addingTimeInterval(8.2))
            }
        }
        return .terminateLater
    }
    func finishTermination(deadline: Date) {
        youtube.destroy()
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    func writeState(_ text: String) throws {
        guard let data = text.data(using: .utf8), data.count < 20_000_000,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["version"] as? Int == 1, object["sessions"] is [Any] else {
            throw NSError(domain: "DeepWork", code: 1)
        }
        try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: stateURL, options: .atomic)
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        if message.name == "calendar", let request = message.body as? [String: Any] {
            calendar.handle(request) { [weak self] result in
                var response = result; response["requestId"] = request["requestId"]
                self?.callWeb("calendarResult", value: response)
            }
            return
        }
        if message.name == "audio", let request = message.body as? [String: Any] {
            audioRequestID = request["requestId"] as? Int ?? audioRequestID
            if request["action"] as? String == "import" { chooseMusicFiles() } else { handleAudio(request) }
            return
        }
        if message.name == "verifyLifecycle", verification != nil, let request = message.body as? [String: Any], let js = request["youtubeStub"] as? String { youtube.injectVerification(js); return }
        if message.name == "verifyLifecycle", verification != nil, let request = message.body as? [String: Any], request["action"] as? String == "importAudio", let paths = request["paths"] as? [String] {
            importMusic(paths.map { URL(fileURLWithPath: $0) }); return
        }
        if message.name == "verifyLifecycle", verification != nil, let reason = message.body as? String {
            if reason.hasPrefix("notch:") { notchAction(String(reason.dropFirst(6))); return }
            if reason == "close" { window.performClose(nil); showWindow() }
            if reason == "sleep" { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil) }
            if reason == "normal" { window.setContentSize(NSSize(width: 560, height: 660)) }
            if reason == "compact" { window.setContentSize(NSSize(width: 420, height: 520)) }
            if reason == "hide" { NSApp.hide(nil) }
            return
        }
        if message.name == "store", let text = message.body as? String {
            do { try writeState(text) }
            catch { webView.evaluateJavaScript("window.dispatchEvent(new CustomEvent('storage-result',{detail:true}))", completionHandler: nil) }
        } else if message.name == "status", let info = message.body as? [String: Any] {
            statusItem.button?.title = info["text"] as? String ?? "◒"
            notch?.update(info)
            statusItem.button?.toolTip = info["tooltip"] as? String ?? "Deep Work"
            let running = info["running"] as? Bool ?? false
            let phase = info["phase"] as? String ?? "ready"
            if lastPhase == "running" && phase == "review" && options.completionFeedbackAllowed {
                NSSound(named: "Glass")?.play()
                if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
            }
            lastPhase = phase
            if running && activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Sesión de concentración") }
            if !running, let token = activity { ProcessInfo.processInfo.endActivity(token); activity = nil }
        }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let resources = Bundle.main.resourceURL else { decisionHandler(.cancel); return }
        let bundledFile = url.isFileURL && url.standardizedFileURL.path.hasPrefix(resources.path + "/")
        let bundledModule = url.scheme == "deepwork" && url.host == "app"
        decisionHandler(bundledFile || bundledModule ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // WebKit can throttle JavaScript timers when its window is occluded.
        // A macOS timer also drives the clock so menu-bar time stays current.
        clockTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.usingYouTube {
                    if self.youtube.snapshot["connected"] as? Bool == true { self.youtube.handle(["action": "status"]) }
                }
                else { self.publishAudio() }
                guard self.lastPhase == "running" else { return }
                self.webView.evaluateJavaScript("window.deepWork?.tick()", completionHandler: nil)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
        verification?.run(webView: webView, audio: audio, youtube: youtube, statusItem: statusItem, calendarBackend: calendar.fakeURL == nil ? "EventKit" : "fake")
    }
}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
