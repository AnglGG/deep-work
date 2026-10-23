import AppKit
import WebKit

@MainActor
final class VerificationController: NSObject, WKScriptMessageHandler {
    private var onMessage: ((Any) -> Void)?
    var becameActive = false
    private let verifyScript: String?
    private let outputDirectory: URL?
    private let enforceSilentOutput: Bool
    private var statusNotch: NotchController?

    func observeStatus(_ status: NativeStatus) {
        if statusNotch == nil {
            let controller = NotchController { _ in }
            controller.enabled = false
            statusNotch = controller
        }
        statusNotch?.update(status)
    }

    private var diagnosticEvents: [[String: Any]] = []

    private func record(_ component: String, _ event: [String: Any]) {
        diagnosticEvents.append(event.merging(["component": component]) { _, new in new })
        if diagnosticEvents.count > 512 { diagnosticEvents.removeFirst() }
    }

    init(scriptPath: String?, directory: URL?, enforceSilentOutput: Bool) {
        verifyScript = scriptPath
        outputDirectory = directory
        self.enforceSilentOutput = enforceSilentOutput
    }

    func attach(
        to content: WKUserContentController, window: NSWindow, audio: LocalAudioController, youtube: YouTubeAudioController, player: YouTubePlayer,
        importMusic: @escaping ([URL]) -> Void, notchAction: @escaping (String) -> Void,
        showWindow: @escaping () -> Void, undoEdit: @escaping () -> Void
    ) {
        audio.onDiagnostic = { [weak self] in self?.record("audio", $0) }
        youtube.onDiagnostic = { [weak self] in self?.record("youtube-policy", $0) }
        player.onDiagnostic = { [weak self] in self?.record("youtube-player", $0) }
        configure(content)
        content.add(self, name: "verifyLifecycle")
        onMessage = { [weak self] body in
            if let request = body as? [String: Any], let script = request["youtubeStub"] as? String {
                self?.injectYouTube(script, player: player, controller: youtube)
                return
            }
            if let request = body as? [String: Any], request["action"] as? String == "importAudio",
                let paths = request["paths"] as? [String]
            {
                importMusic(paths.map { URL(fileURLWithPath: $0) })
                return
            }
            guard let reason = body as? String else { return }
            if reason.hasPrefix("notch:") {
                notchAction(String(reason.dropFirst(6)))
                return
            }
            if reason == "close" {
                window.performClose(nil)
                showWindow()
            }
            if reason == "sleep" {
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            }
            if reason == "undoEdit" { undoEdit() }
            if reason == "normal" { window.setContentSize(NSSize(width: 560, height: 660)) }
            if reason == "wide" { window.setContentSize(NSSize(width: 980, height: 760)) }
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
            player.embeddedCommand(script, completion: controller.afterCommand())
        }
    }

    func stateUnreadable(_ error: Error) -> Never {
        print("Verification state is unreadable: \(error)")
        exit(1)
    }

    func configure(_ controller: WKUserContentController) {
        // Hidden-window captures cannot advance CSS motion.
        controller.addUserScript(
            WKUserScript(
                source: "document.documentElement.classList.add('verify')", injectionTime: .atDocumentEnd,
                forMainFrameOnly: true))
    }

    private func makeReport(
        result: Result<Any, Error>, audio: LocalAudioController, youtube: YouTubeAudioController,
        statusItem: NSStatusItem, calendarBackend: String
    ) -> [String: Any] {
        var report: [String: Any]
        switch result {
        case .success(let value): report = value as? [String: Any] ?? ["error": "No result"]
        case .failure(let error): report = ["error": error.localizedDescription]
        }
        report["diagnostics"] = diagnosticEvents
        report["calendarBackend"] = calendarBackend
        report["nativeAudio"] = audio.snapshot
        report["youtubeAudio"] = youtube.snapshot
        report["menuBar"] = [
            "text": statusItem.button?.title ?? "", "tooltip": statusItem.button?.toolTip ?? "",
            "isVisible": statusItem.isVisible,
        ]
        if let model = statusNotch?.model {
            report["notch"] = ["mode": model.mode, "clock": model.remaining, "phase": model.phase,
                               "progress": model.progress]
        }
        var checks = report["checks"] as? [[String: Any]] ?? []
        if enforceSilentOutput {
            checks.append(["name": "Verification status item is invisible", "passed": !statusItem.isVisible])
            checks.append([
                "name": "Verification native audio output is muted",
                "passed": audio.snapshot["outputMuted"] as? Bool == true && audio.snapshot["outputGain"] as? Float == 0,
            ])
        }
        report["checks"] = checks
        report["verification"] = ["becameActive": becameActive]
        report["passed"] =
            report["passed"] as? Bool == true && !becameActive && checks.allSatisfy { $0["passed"] as? Bool == true }
        return report
    }

    func run(
        webView: WKWebView, audio: LocalAudioController, youtube: YouTubeAudioController, statusItem: NSStatusItem,
        calendarBackend: String
    ) {
        guard let scriptPath = verifyScript, let directory = outputDirectory else { return }
        do {
            let script = """
                const moduleDeadline = Date.now() + 5000;
                while (!window.deepWork && Date.now() < moduleDeadline) await new Promise(resolve => setTimeout(resolve, 10));
                if (!window.deepWork) throw new Error('Web modules did not initialize within five seconds');
                """ + "\n" + (try String(contentsOfFile: scriptPath, encoding: .utf8))
            let stylesheet = try String(
                contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/web/style.css"),
                encoding: .utf8)
            webView.callAsyncJavaScript(
                script, arguments: ["verificationStylesheet": stylesheet, "verificationDirectory": directory.path],
                in: nil, in: .page,
                completionHandler: { result in
                    let report = self.makeReport(
                        result: result, audio: audio, youtube: youtube, statusItem: statusItem,
                        calendarBackend: calendarBackend)
                    do {
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                        let name = URL(fileURLWithPath: scriptPath).deletingPathExtension().lastPathComponent
                        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
                            .write(to: directory.appendingPathComponent(name + ".json"))
                        webView.takeSnapshot(with: nil) { image, _ in
                            if let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
                                let png = bitmap.representation(using: .png, properties: [:])
                            {
                                try? png.write(to: directory.appendingPathComponent(name + ".png"))
                            }
                            let passed = report["passed"] as? Bool == true
                            print(
                                String(
                                    data: (try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys))
                                        ?? Data(), encoding: .utf8) ?? "")
                            exit(passed ? 0 : 1)
                        }
                    } catch {
                        print(error)
                        exit(1)
                    }
                })
        } catch {
            print(error)
            exit(1)
        }
    }

}
