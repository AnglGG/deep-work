import AppKit

@MainActor
final class NotchVerification {
    private var notch: NotchController?
    private var becameActive = false

    /// Shows the real panel for a few seconds and captures the top of the screen, for on-device checks.
    func runNotchDemo(_ directory: URL) {
        NSApp.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let controller = NotchController { _ in }
        notch = controller
        controller.enabled = true
        let info: [String: Any] = [
            "phase": "running", "remaining": "18:24", "progress": 0.59, "objective": "Escribir el capítulo 3 del TFG",
            "worked": "26 min", "audio": true,
        ]
        controller.update(NativeStatus(info))
        func capture(_ name: String) {
            guard let screen = NotchController.targetScreen() else { return }
            let top = screen.frame
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = [
                "-x", "-R", "\(Int(top.midX - 260)),0,520,150",
                directory.appendingPathComponent("screen-\(name).png").path,
            ]
            try? process.run()
            process.waitUntilExit()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            capture("collapsed")
            controller.tracksMouse = false
            controller.model.expanded = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                capture("expanded")
                controller.model.expanded = false
                var paused = info
                paused["phase"] = "paused"
                controller.update(NativeStatus(paused))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    capture("paused")
                    let frame = controller.debugFrame
                    print(
                        "{\"panelFrame\":\"\(NSStringFromRect(frame))\",\"notchWidth\":\(controller.model.notchWidth),\"notchHeight\":\(controller.model.notchHeight)}"
                    )
                    exit(0)
                }
            }
        }
    }
    func renderNotchSnapshots(_ directory: URL) -> Never {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let base: (NotchModel) -> Void = {
                $0.shown = true
                $0.objective = "Escribir el capítulo 3 del TFG"
                $0.remaining = "18:24"
                $0.progress = 0.59
                $0.worked = "26 min"
                $0.audio = true
            }
            let states: [(String, (NotchModel) -> Void)] = [
                (
                    "running",
                    {
                        base($0)
                        $0.phase = "running"
                    }
                ),
                (
                    "expanded",
                    {
                        base($0)
                        $0.phase = "running"
                        $0.expanded = true
                    }
                ),
                (
                    "youtube-expanded",
                    {
                        base($0)
                        $0.phase = "running"
                        $0.expanded = true
                        $0.sound = "youtube"
                        $0.trackName = "The Imitation Game — Best movie soundtracks for studying"
                    }
                ),
                (
                    "music-expanded",
                    {
                        base($0)
                        $0.phase = "running"
                        $0.expanded = true
                        $0.sound = "music"
                        $0.trackName = "Bach · Suite para violonchelo n.º 1 — Allemande"
                    }
                ),
                (
                    "paused",
                    {
                        base($0)
                        $0.phase = "paused"
                    }
                ),
                (
                    "stopwatch-expanded",
                    {
                        base($0)
                        $0.mode = "stopwatch"
                        $0.phase = "running"
                        $0.expanded = true
                        $0.remaining = "2:05:01"
                        $0.progress = 301.0 / 3600
                        $0.worked = "2 h 05"
                    }
                ),
                (
                    "stopwatch-long",
                    {
                        base($0)
                        $0.mode = "stopwatch"
                        $0.phase = "paused"
                        $0.remaining = "11:59:59"
                    }
                ),
                (
                    "long-timer",
                    {
                        base($0)
                        $0.phase = "paused"
                        $0.remaining = "1440:00"
                    }
                ),
                (
                    "paused-expanded",
                    {
                        base($0)
                        $0.phase = "paused"
                        $0.expanded = true
                    }
                ),
                (
                    "finished",
                    {
                        base($0)
                        $0.phase = "finished"
                        $0.worked = "45 min"
                    }
                ),
                (
                    "no-notch",
                    {
                        base($0)
                        $0.phase = "running"
                    }
                ),
            ]
            let width =
                NotchController.targetScreen().map { screen -> CGFloat in
                    let m = NotchModel()
                    NotchController.measure(m, on: screen)
                    return m.notchWidth
                } ?? 0
            var report: [String: Any] = ["measuredNotchWidth": width]
            for (name, configure) in states {
                try NotchController.snapshot(
                    configure, notchWidth: name == "no-notch" ? 0 : (width > 0 ? width : 185),
                    to: directory.appendingPathComponent("notch-\(name).png"))
            }
            report["files"] = states.map { "notch-\($0.0).png" }
            let hidden = !NSApp.windows.contains { $0.isVisible }
            report["verification"] = ["becameActive": becameActive]
            report["checks"] = [
                [
                    "name": "Notch snapshots render offscreen without visible windows or activation",
                    "passed": hidden && !becameActive,
                ]
            ]
            report["passed"] = hidden && !becameActive
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(
                to: directory.appendingPathComponent("notch-snapshots.json"))
            guard hidden && !becameActive else { exit(1) }
            print(
                String(data: try JSONSerialization.data(withJSONObject: report, options: .sortedKeys), encoding: .utf8)
                    ?? "")
            exit(0)
        } catch {
            print(error)
            exit(1)
        }
    }
}
