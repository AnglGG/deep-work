import AppKit
import WebKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var bridge: WebBridge!
    var statusBar: StatusBarController!
    var audio: LocalAudioController!
    var calendar: (any CalendarHandling)!
    var youtube: YouTubeAudioController!
    var youtubePlayer: YouTubePlayer!
    var notch: NotchController?
    var notchMenuItem: NSMenuItem?
    var sleepObserver: NSObjectProtocol?
    let options: RuntimeOptions
    let verification: VerificationController?
    let stateStore: StateStore
    var stateURL: URL { stateStore.url }

    override init() {
        let runtime = NativeRuntime(arguments: CommandLine.arguments)
        options = runtime.options
        verification = runtime.verification
        stateStore = StateStore(directory: options.stateDirectory)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if NativeRuntime.runStandaloneMode(arguments: CommandLine.arguments) { return }
        NSApp.setActivationPolicy(options.activationPolicy)
        makeMenu()
        if let fixtureURL = options.calendarFixtureURL {
            calendar = CalendarFixture(url: fixtureURL)
        } else {
            calendar = CalendarController()
        }
        audio = LocalAudioController(directory: stateURL.deletingLastPathComponent().appendingPathComponent("Audio", isDirectory: true), bundledDirectory: Bundle.main.resourceURL?.appendingPathComponent("music", isDirectory: true), outputMuted: options.outputMuted)
        youtubePlayer = YouTubePlayer(embeddedAPI: options.youtubeStub)
        youtube = YouTubeAudioController(playback: youtubePlayer.playback)
        youtubePlayer.onFailure = { [weak self] in self?.youtube.connectionFailed() }
        if let settings = stateStore.settings { youtube.restore(settings) }
        var stateJSON: String?
        do {
            if let json = try stateStore.loadJSON() {
                stateJSON = json
            }
        } catch {
            verification?.stateUnreadable(error)
            let alert = NSAlert()
            alert.messageText = "No se ha podido leer el historial"
            alert.informativeText = "Se ha conservado una copia del archivo original en Deep Work, dentro de Application Support. La app empezará con un historial vacío."
            alert.runModal()
        }
        bridge = WebBridge(audio: audio, youtube: youtube, calendar: calendar, stateStore: stateStore, stateJSON: stateJSON)
        bridge.onImportRequest = { [weak self] in self?.chooseMusicFiles() }
        bridge.onStatus = { [weak self] info in
            self?.statusBar.update(info)
            self?.notch?.update(info)
        }
        bridge.onLoaded = { [weak self] in
            guard let self else { return }
            self.verification?.run(webView: self.webView, audio: self.audio, youtube: self.youtube, statusItem: self.statusBar.item, calendarBackend: self.options.calendarFixtureURL == nil ? "EventKit" : "fake")
        }
        webView = bridge.webView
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
        statusBar = StatusBarController(visible: options.statusItemVisible, completionFeedbackAllowed: options.completionFeedbackAllowed) { [weak self] in self?.showWindow() }
        if options.notchEnabled {
            notch = NotchController { [weak self] action in self?.notchAction(action) }
            notchMenuItem?.state = notch?.enabled == true ? .on : .off
        }
        verification?.attach(to: webView.configuration.userContentController, window: window, youtube: youtube, player: youtubePlayer, importMusic: { [weak self] in self?.bridge.importMusic($0) }, notchAction: { [weak self] in self?.notchAction($0) }, showWindow: { [weak self] in self?.showWindow() })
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
        bridge.callWeb("command", value: action)
        if action == "finish" { showWindow() }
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
            if response == .OK { self?.bridge.importMusic(panel.urls) }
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
                if let text = result as? String { try? self?.stateStore.write(text) }
                self?.finishTermination(deadline: Date().addingTimeInterval(8.2))
            }
        }
        return .terminateLater
    }
    func finishTermination(deadline: Date) {
        youtube.destroy()
        NSApp.reply(toApplicationShouldTerminate: true)
    }


}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
