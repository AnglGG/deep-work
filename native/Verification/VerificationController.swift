import AppKit
import WebKit

@MainActor
final class VerificationController: NSObject, WKScriptMessageHandler {
    private var onMessage: ((Any) -> Void)?
    var becameActive = false
    private let verifyScript: String?
    private let outputDirectory: URL?
    private let enforceSilentOutput: Bool
    private var notch: NotchController?

    init(scriptPath: String?, directory: URL?, enforceSilentOutput: Bool) {
        verifyScript = scriptPath
        outputDirectory = directory
        self.enforceSilentOutput = enforceSilentOutput
    }

    func attach(to content: WKUserContentController, window: NSWindow, youtube: YouTubeAudioController, player: YouTubePlayer, importMusic: @escaping ([URL]) -> Void, notchAction: @escaping (String) -> Void, showWindow: @escaping () -> Void) {
        configure(content)
        content.add(self, name: "verifyLifecycle")
        onMessage = { [weak self] body in
            if let request = body as? [String: Any], let script = request["youtubeStub"] as? String {
                self?.injectYouTube(script, player: player, controller: youtube)
                return
            }
            if let request = body as? [String: Any], request["action"] as? String == "importAudio", let paths = request["paths"] as? [String] {
                importMusic(paths.map { URL(fileURLWithPath: $0) })
                return
            }
            guard let reason = body as? String else { return }
            if reason.hasPrefix("notch:") {
                notchAction(String(reason.dropFirst(6)))
                return
            }
            if reason == "close" { window.performClose(nil); showWindow() }
            if reason == "sleep" { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil) }
            if reason == "normal" { window.setContentSize(NSSize(width: 560, height: 660)) }
            if reason == "compact" { window.setContentSize(NSSize(width: 420, height: 520)) }
            if reason == "hide" { NSApp.hide(nil) }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        onMessage?(message.body)
    }

    func injectYouTube(_ script: String, player: YouTubePlayer, controller: YouTubeAudioController) {
        guard player.acceptsEmbeddedCommands else { return }
        if script == "offline" {
            player.connectionUnavailable = true
            controller.connectionFailed()
        } else if script == "online" {
            player.connectionUnavailable = false
        } else {
            controller.sendPlayerCommand(script)
        }
    }

    func stateUnreadable(_ error: Error) -> Never {
        print("Verification state is unreadable: \(error)")
        exit(1)
    }

    func configure(_ controller: WKUserContentController) {
        // Hidden-window captures cannot advance CSS motion.
        controller.addUserScript(WKUserScript(source: "document.documentElement.classList.add('verify')", injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    func run(webView: WKWebView, audio: LocalAudioController, youtube: YouTubeAudioController, statusItem: NSStatusItem, calendarBackend: String) {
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
                report["calendarBackend"] = calendarBackend
                report["nativeAudio"] = audio.snapshot
                report["youtubeAudio"] = youtube.snapshot
                report["menuBar"] = ["text": statusItem.button?.title ?? "", "tooltip": statusItem.button?.toolTip ?? "", "isVisible": statusItem.isVisible]
                var checks = report["checks"] as? [[String: Any]] ?? []
                if self.enforceSilentOutput {
                    checks.append(["name": "Verification status item is invisible", "passed": !statusItem.isVisible])
                    checks.append(["name": "Verification native audio output is muted", "passed": audio.snapshot["outputMuted"] as? Bool == true && audio.snapshot["outputGain"] as? Float == 0])
                }
                report["checks"] = checks
                report["verification"] = ["becameActive": self.becameActive]
                report["passed"] = report["passed"] as? Bool == true && !self.becameActive && checks.allSatisfy { $0["passed"] as? Bool == true }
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
            report["verification"] = ["becameActive": becameActive]
            report["checks"] = [["name": "Notch snapshots render offscreen without visible windows or activation", "passed": hidden && !becameActive]]
            report["passed"] = hidden && !becameActive
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("notch-snapshots.json"))
            guard hidden && !becameActive else { exit(1) }
            print(String(data: try JSONSerialization.data(withJSONObject: report, options: .sortedKeys), encoding: .utf8) ?? "")
            exit(0)
        } catch { print(error); exit(1) }
    }
}
