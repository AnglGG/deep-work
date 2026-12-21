import AppKit
import Foundation

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let checks = Checks()
var becameActive = app.isActive
var visibleMaximum = 0
let activityToken = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in becameActive = true }
let windowToken = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: nil) { _ in
    visibleMaximum = max(visibleMaximum, app.windows.filter(\.isVisible).count)
}
var failure: String?
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    if CommandLine.arguments.contains("--restore") { try restore(root) }
    else {
        try completionLifecycleChecks(root, checks)
        try legacySpringChecks(checks)
        try formattingChecks(checks)
        try totalsBenchmark(checks)
        try hostChecks(root, checks)
        try menuLifecycleChecks(root, checks)
        try systemActionsChecks(root, checks)
        try visualChecks(root, checks)
        try footerChecks(root, checks)
        try systemNotchMotionChecks(root, checks)
        try systemNotchSpaceRecoveryChecks(checks)
        try systemNotchScreenCaptureChecks(checks)
        try notchMotionChecks(root, checks)
        try notchChecks(root, checks)
        try notchNoticeChecks(root, checks)
        try notchAccessibilityChecks(root, checks)
        try restorationChecks(root, checks)
    }
} catch { failure = String(describing: error) }
NotificationCenter.default.removeObserver(activityToken); NotificationCenter.default.removeObserver(windowToken)
let visible = max(visibleMaximum, app.windows.filter(\.isVisible).count)
let passed = failure == nil && !becameActive && !app.isActive && visible == 0
let report: [String: Any] = ["passed": passed, "checks": checks.values, "error": failure ?? "",
    "verification": ["becameActive": becameActive || app.isActive], "windowCountVisible": visible,
    "nativeAudio": ["outputMuted": true, "backend": "no audio engine constructed"],
    "adapters": ["systemStatus": "compiled, not instantiated", "systemNotch": "instantiated with hidden presenter; production animation and local hover"],
    "backend": "AppKit hidden fixtures with real Sessions and compatible document"]
if !CommandLine.arguments.contains("--restore") {
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("native-module.json"))
}
if !passed { fputs((failure ?? "Unexpected activation/visible window") + "\n", stderr); exit(1) }
