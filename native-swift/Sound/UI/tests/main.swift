import AppKit
import SoundUI
import SoundDomain

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let checks = Checks()
var failure = "", becameActive = app.isActive
let observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: app, queue: .main) { _ in becameActive = true }
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try MainActor.assumeIsolated {
        try test_shouldRefreshVisibleFields_whenPresentationChanges(checks)
        try noiseRedesignChecks(root, checks); try uiChecks(root, checks)
        try designChecks(root, checks); try playbackIdentityChecks(root, checks)
    }
} catch { failure = String(describing: error) }
NotificationCenter.default.removeObserver(observer)
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": becameActive || app.isActive],
    "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true, "engine": "offline state fixture, no audio handles"],
    "limits": "Local AppKit events, hidden window; no foreground human focus or VoiceOver"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
