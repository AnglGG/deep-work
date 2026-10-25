// Explicitly opt-in visible fixture; never compiled into the ordinary hidden verification harness.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
var checks: [[String: Any]] = [], errorText = "", becameActive = app.isActive
let observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
    object: app, queue: nil) { _ in becameActive = true }
do {
    try MainActor.assumeIsolated {
        let run = CommandLine.arguments.contains("--calendar-workload") ? visibleCalendarLatencyChecks : visibleLatencyChecks
        try run(root) { name, passed in
            checks.append(["name": name, "passed": passed])
            if !passed { throw NSError(domain: name, code: 1) }
        }
    }
} catch { errorText = String(describing: error) }
NotificationCenter.default.removeObserver(observer)
let visible = app.windows.filter(\.isVisible).count
let passed = errorText.isEmpty && !becameActive && !app.isActive && visible == 0
let report: [String: Any] = ["passed": passed, "error": errorText, "checks": checks,
    "becameActive": becameActive || app.isActive, "windowCountVisibleAtEnd": visible,
    "scope": "synthetic data, fakes, nonactivating window, local events, own windowID capture only"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("diagnostic.json"))
if !passed { fputs(errorText + "\n", stderr); exit(1) }
