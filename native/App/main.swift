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
    var verificationBecameActive = false
    let verifyScript: String?
    let outputDirectory: URL?
    let stateURL: URL

    override init() {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--verify") ?? args.firstIndex(of: "--youtube-live-test") ?? args.firstIndex(of: "--calendar-live-test"), args.count > index + 2 {
            verifyScript = args[index + 1]
            outputDirectory = URL(fileURLWithPath: args[index + 2], isDirectory: true)
        } else { verifyScript = nil; outputDirectory = nil }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        stateURL = (outputDirectory ?? support.appendingPathComponent("Deep Work", isDirectory: true)).appendingPathComponent("state.json")
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--notch-snapshots"), args.count > index + 1 {
            NSApp.setActivationPolicy(.prohibited)
            renderNotchSnapshots(URL(fileURLWithPath: args[index + 1], isDirectory: true))
        }
        if let index = args.firstIndex(of: "--notch-demo"), args.count > index + 1 { runNotchDemo(URL(fileURLWithPath: args[index + 1], isDirectory: true)); return }
        let liveVerification = verifyScript != nil && args.contains("--live-notch")
        let liveYouTube = args.contains("--youtube-live-test") && !args.contains("--verify")
        NSApp.setActivationPolicy(verifyScript == nil ? .regular : (liveVerification ? .accessory : .prohibited))
        makeMenu()
        calendar = CalendarController(fakeURL: args.contains("--verify") ? stateURL.deletingLastPathComponent().appendingPathComponent("calendar-fake.json") : nil)
        audio = LocalAudioController(directory: stateURL.deletingLastPathComponent().appendingPathComponent("Audio", isDirectory: true), bundledDirectory: Bundle.main.resourceURL?.appendingPathComponent("music", isDirectory: true), outputMuted: args.contains("--verify") && !liveVerification)
        let stub = verifyScript != nil && !liveYouTube ? ((try? String(contentsOf: URL(fileURLWithPath: verifyScript!).deletingLastPathComponent().appendingPathComponent("youtube-stub.js"), encoding: .utf8)) ?? "/* Missing offline fixture; never use network in verify. */") : nil
        youtube = YouTubeAudioController(stub: stub)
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
        if verifyScript != nil { controller.add(self, name: "verifyLifecycle") }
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
                if verifyScript != nil { print("Verification state is unreadable: \(error)"); exit(1) }
                alert.runModal()
            }
        }
        // Verification captures a hidden window, where CSS motion never advances.
        if verifyScript != nil { controller.addUserScript(WKUserScript(source: "document.documentElement.classList.add('verify')", injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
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
        if verifyScript != nil, let index = args.firstIndex(of: "--verify-theme"), args.count > index + 1 {
            window.appearance = NSAppearance(named: args[index + 1] == "light" ? .aqua : .darkAqua)
        }
        window.minSize = NSSize(width: 420, height: 520)
        window.contentView = webView
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(calibratedWhite: 0.067, alpha: 1) : NSColor(calibratedWhite: 0.98, alpha: 1) }
        window.setFrameAutosaveName(verifyScript == nil ? "DeepWorkMain" : "DeepWorkVerification")
        window.center()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if args.contains("--verify") && !liveVerification { statusItem.isVisible = false }
        statusItem.button?.title = "◒"
        statusItem.button?.toolTip = "Deep Work"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(showWindow)
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        if verifyScript == nil || liveVerification {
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
        if verifyScript != nil {
            // Verification drives WKWebView directly; it must not activate macOS windows.
            return
        } else {
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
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
        guard verifyScript == nil else { return }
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
    /// Shows the real panel for a few seconds and captures the top of the screen, for on-device checks.
    func runNotchDemo(_ directory: URL) {
        NSApp.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let controller = NotchController { _ in }
        notch = controller
        controller.enabled = true
        let info: [String: Any] = ["phase": "running", "remaining": "18:24", "progress": 0.59, "objective": "Escribir el capítulo 3 del TFG", "worked": "26 min", "audio": true, "interruptions": 0]
        controller.update(info)
        func capture(_ name: String) {
            guard let screen = NotchController.targetScreen() else { return }
            let top = screen.frame
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-R", "\(Int(top.midX - 260)),0,520,150", directory.appendingPathComponent("screen-\(name).png").path]
            try? process.run(); process.waitUntilExit()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            capture("collapsed")
            controller.tracksMouse = false
            controller.model.expanded = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                capture("expanded")
                controller.model.expanded = false
                var paused = info; paused["phase"] = "paused"
                controller.update(paused)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    capture("paused")
                    let frame = controller.debugFrame
                    print("{\"panelFrame\":\"\(NSStringFromRect(frame))\",\"notchWidth\":\(controller.model.notchWidth),\"notchHeight\":\(controller.model.notchHeight)}")
                    exit(0)
                }
            }
        }
    }
    func renderNotchSnapshots(_ directory: URL) -> Never {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let base: (NotchModel) -> Void = { $0.shown = true; $0.objective = "Escribir el capítulo 3 del TFG"; $0.remaining = "18:24"; $0.progress = 0.59; $0.worked = "26 min"; $0.audio = true }
            let states: [(String, (NotchModel) -> Void)] = [
                ("running", { base($0); $0.phase = "running" }),
                ("expanded", { base($0); $0.phase = "running"; $0.expanded = true; $0.interruptions = 2 }),
                ("youtube-expanded", { base($0); $0.phase = "running"; $0.expanded = true; $0.sound = "youtube"; $0.trackName = "The Imitation Game — Best movie soundtracks for studying" }),
                ("music-expanded", { base($0); $0.phase = "running"; $0.expanded = true; $0.sound = "music"; $0.trackName = "Bach · Suite para violonchelo n.º 1 — Allemande" }),
                ("paused", { base($0); $0.phase = "paused" }),
                ("long-timer", { base($0); $0.phase = "paused"; $0.remaining = "1440:00" }),
                ("paused-expanded", { base($0); $0.phase = "paused"; $0.expanded = true }),
                ("review", { base($0); $0.phase = "review"; $0.worked = "45 min" }),
                ("no-notch", { base($0); $0.phase = "running" }),
            ]
            let width = NotchController.targetScreen().map { screen -> CGFloat in let m = NotchModel(); NotchController.measure(m, on: screen); return m.notchWidth } ?? 0
            var report: [String: Any] = ["measuredNotchWidth": width]
            for (name, configure) in states {
                try NotchController.snapshot(configure, notchWidth: name == "no-notch" ? 0 : (width > 0 ? width : 185), to: directory.appendingPathComponent("notch-\(name).png"))
            }
            report["files"] = states.map { "notch-\($0.0).png" }
            let hidden = !NSApp.windows.contains { $0.isVisible }
            report["verification"] = ["becameActive": verificationBecameActive]
            report["checks"] = [["name": "Notch snapshots render offscreen without visible windows or activation", "passed": hidden && !verificationBecameActive]]
            report["passed"] = hidden && !verificationBecameActive
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("notch-snapshots.json"))
            guard hidden && !verificationBecameActive else { exit(1) }
            print(String(data: try JSONSerialization.data(withJSONObject: report, options: .sortedKeys), encoding: .utf8) ?? "")
            exit(0)
        } catch { print(error); exit(1) }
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
        if verifyScript != nil { verificationBecameActive = true }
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
        if message.name == "verifyLifecycle", verifyScript != nil, let request = message.body as? [String: Any], let js = request["youtubeStub"] as? String { youtube.injectVerification(js); return }
        if message.name == "verifyLifecycle", verifyScript != nil, let request = message.body as? [String: Any], request["action"] as? String == "importAudio", let paths = request["paths"] as? [String] {
            importMusic(paths.map { URL(fileURLWithPath: $0) }); return
        }
        if message.name == "verifyLifecycle", verifyScript != nil, let reason = message.body as? String {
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
            if lastPhase == "running" && phase == "review" && verifyScript == nil {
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
        guard let scriptPath = verifyScript, let directory = outputDirectory else { return }
        do {
            let script = """
            const moduleDeadline = Date.now() + 5000;
            while (!window.deepWork && Date.now() < moduleDeadline) await new Promise(resolve => setTimeout(resolve, 10));
            if (!window.deepWork) throw new Error('Web modules did not initialize within five seconds');
            """ + "\n" + (try String(contentsOfFile: scriptPath, encoding: .utf8))
            let stylesheet = try String(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/web/style.css"), encoding: .utf8)
            webView.callAsyncJavaScript(script, arguments: ["verificationStylesheet": stylesheet, "verificationDirectory": directory.path], in: nil, in: .page, completionHandler: { result in
                var report: [String: Any]
                switch result {
                case .success(let value): report = value as? [String: Any] ?? ["error": "No result"]
                case .failure(let error): report = ["error": error.localizedDescription]
                }
                report["calendarBackend"] = self.calendar.fakeURL == nil ? "EventKit" : "fake"
                report["nativeAudio"] = self.audio?.snapshot
                report["youtubeAudio"] = self.youtube?.snapshot
                report["menuBar"] = ["text": self.statusItem.button?.title ?? "", "tooltip": self.statusItem.button?.toolTip ?? "", "isVisible": self.statusItem.isVisible]
                var checks = report["checks"] as? [[String: Any]] ?? []
                if CommandLine.arguments.contains("--verify") && !CommandLine.arguments.contains("--live-notch") {
                    checks.append(["name": "Verification status item is invisible", "passed": !self.statusItem.isVisible])
                    checks.append(["name": "Verification native audio output is muted", "passed": self.audio.snapshot["outputMuted"] as? Bool == true && self.audio.snapshot["outputGain"] as? Float == 0])
                }
                report["checks"] = checks
                report["verification"] = ["becameActive": self.verificationBecameActive]
                report["passed"] = report["passed"] as? Bool == true && !self.verificationBecameActive && checks.allSatisfy { $0["passed"] as? Bool == true }
                do {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let name = URL(fileURLWithPath: scriptPath).deletingPathExtension().lastPathComponent
                    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent(name + ".json"))
                    webView.takeSnapshot(with: nil) { image, _ in
                        if let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:]) {
                            try? png.write(to: directory.appendingPathComponent(name + ".png"))
                        }
                        let passed = report["passed"] as? Bool == true
                        print(String(data: (try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys)) ?? Data(), encoding: .utf8) ?? "")
                        exit(passed ? 0 : 1)
                    }
                } catch { print(error); exit(1) }
            })
        } catch { print(error); exit(1) }
    }
}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
