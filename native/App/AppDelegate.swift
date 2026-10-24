import AppKit
import WebKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var runtimeClock: RuntimeClock!
    var bridge: WebBridge!
    var statusBar: StatusBarController!
    var audio: LocalAudioController!
    var calendar: (any CalendarHandling)!
    var youtube: YouTubeAudioController!
    var youtubePlayer: YouTubePlayer!
    var playback: PlaybackCoordinator!
    var notch: NotchController?
    var notchMenuItem: NSMenuItem?
    var sleepObserver: NSObjectProtocol?
    let options: RuntimeOptions
    let verification: VerificationController?
    let stateStore: StateStore
    var stateURL: URL { stateStore.url }

    init(options: RuntimeOptions, verification: VerificationController?) {
        self.options = options
        self.verification = verification
        stateStore = StateStore(directory: options.stateDirectory)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if options.launchStandaloneMode() { return }
        NSApp.setActivationPolicy(options.activationPolicy)
        makeMenu()
        composeDomains()
        let stateJSON = loadStateJSON()
        connectWebBridge(stateJSON: stateJSON)
        window = MainWindow(
            content: webView, configuredAppearance: options.appearance, frameAutosaveName: options.frameAutosaveName)
        applyAppearance(AppearanceMode(rawValue: stateStore.settings?[StateKey.appearance.rawValue] as? String ?? "system") ?? .system)
        window.delegate = self
        statusBar = StatusBarController(
            visible: options.statusItemVisible, completionFeedbackAllowed: options.completionFeedbackAllowed
        ) { [weak self] in self?.showWindow() }
        if options.notchEnabled {
            notch = NotchController { [weak self] action in self?.notchAction(action) }
            notchMenuItem?.state = notch?.enabled == true ? .on : .off
        }
        verification?.attach(
            to: webView.configuration.userContentController, window: window, audio: audio, youtube: youtube, player: youtubePlayer,
            importMusic: { [weak self] in self?.bridge.importMusic($0) },
            notchAction: { [weak self] value in
                if let command = Command(wireValue: value) { self?.notchAction(command) }
            }, showWindow: { [weak self] in self?.showWindow() },
            undoEdit: { [weak self] in self?.undoCalendarOrText() })
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.bridge.pause("sleep") }
        }
        webView.load(URLRequest(url: URL(string: "deepwork://app/index.html")!))
        showWindow()
    }

    private func composeDomains() {
        if let fixtureURL = options.calendarFixtureURL {
            calendar = CalendarFixture(url: fixtureURL)
        } else {
            calendar = CalendarController()
        }
        audio = LocalAudioController(
            directory: stateURL.deletingLastPathComponent().appendingPathComponent("Audio", isDirectory: true),
            bundledDirectory: Bundle.main.resourceURL?.appendingPathComponent("music", isDirectory: true),
            outputMuted: options.outputMuted)
        youtubePlayer = YouTubePlayer(embeddedAPI: options.youtubeStub)
        youtube = YouTubeAudioController(playback: youtubePlayer, makePlayback: { [stub = options.youtubeStub] in YouTubePlayer(embeddedAPI: stub) })
        if let settings = stateStore.settings { youtube.restore(YouTubeRestore(settings)) }
        playback = PlaybackCoordinator(audio: audio, youtube: youtube)
    }

    private func loadStateJSON() -> String? {
        var stateJSON: String?
        do {
            if let json = try stateStore.loadJSON() {
                stateJSON = json
            }
        } catch {
            verification?.stateUnreadable(error)
            let alert = NSAlert()
            alert.messageText = "No se ha podido leer el historial"
            alert.informativeText =
                "Se ha conservado una copia del archivo original en Deep Work, dentro de Application Support. La app empezará con un historial vacío."
            alert.runModal()
        }
        return stateJSON
    }

    private func connectWebBridge(stateJSON: String?) {
        bridge = WebBridge(
            playback: playback, calendar: calendar, stateStore: stateStore, stateJSON: stateJSON, hapticsEnabled: !options.outputMuted)
        bridge.onAppearance = { [weak self] mode in self?.applyAppearance(mode) }
        bridge.onImportRequest = { [weak self] in self?.chooseMusicFiles() }
        bridge.onStatus = { [weak self] info in
            self?.runtimeClock?.updateActivity(running: info.phase == "running", audioPlaying: info.audio)
            self?.verification?.observeStatus(info)
            self?.statusBar.update(info)
            self?.notch?.update(info)
        }
        runtimeClock = RuntimeClock { [weak self] in
            guard let self else { return }
            self.playback.poll()
            self.bridge.tickIfRunning()
        }
        bridge.onLoaded = { [weak self] in
            guard let self else { return }
            self.runtimeClock.start()
            self.verification?.run(
                webView: self.webView, audio: self.audio, youtube: self.youtube, statusItem: self.statusBar.item,
                calendarBackend: self.options.calendarFixtureURL == nil ? "EventKit" : "fake")
        }
        webView = bridge.webView
    }

    private func applyAppearance(_ mode: AppearanceMode) {
        switch mode {
        case .light: window.appearance = NSAppearance(named: .aqua)
        case .dark: window.appearance = NSAppearance(named: .darkAqua)
        case .system: window.appearance = options.appearance
        }
    }

    @objc func showWindow() {
        guard options.windowPresentationAllowed else { return }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func pauseFromMenu() { bridge.pause("manual") }
    @objc func toggleNotch() {
        guard let notch else { return }
        notch.enabled.toggle()
        notchMenuItem?.state = notch.enabled ? .on : .off
    }
    func notchAction(_ action: Command) {
        if action.wireValue == CommandName.open.rawValue {
            showWindow()
            return
        }
        bridge.callWeb("command", value: action.wireValue)
        if action.wireValue == CommandName.finish.rawValue { showWindow() }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        bridge.pause("close")
        sender.orderOut(nil)
        return false
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        verification?.becameActive = true
        bridge?.tick()
        bridge?.callWeb("calendarChanged", value: ["reason": CalendarChangeReason.foreground.rawValue])
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard bridge != nil else { return .terminateNow }
        bridge.prepareForTermination { [weak self] in
            self?.finishTermination()
        }
        return .terminateLater
    }
    func finishTermination() {
        runtimeClock.stop()
        youtube.destroy()
        NSApp.reply(toApplicationShouldTerminate: true)
    }

}
