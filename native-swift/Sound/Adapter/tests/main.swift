import AppKit
import Foundation

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let checks = Checks()
var failure = "", observation: [String: Any] = ["outputMuted": true, "outputGain": 0]
var becameActive = app.isActive
let token = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: app, queue: .main) { _ in becameActive = true }
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try MainActor.assumeIsolated {
        if CommandLine.arguments.contains("--youtube-network") { try networkChecks(root, checks) }
        else if CommandLine.arguments.contains("--identity") { try identityChecks(checks) }
        else if CommandLine.arguments.contains("--commands") { try commandChecks(checks) }
        else if CommandLine.arguments.contains("--iframe-document") { try iframeDocumentChecks(checks) }
        else if CommandLine.arguments.contains("--callbacks") { try callbackChecks(checks) }
        else if CommandLine.arguments.contains("--restore") { try persistenceChecks(root, checks, restore: true) }
        else {
            try identityChecks(checks)
            try commandChecks(checks)
            try iframeDocumentChecks(checks)
            try callbackChecks(checks)
            observation = try audioChecks(root, checks)
            try persistenceChecks(root, checks, restore: false)
            try failureChecks(root, checks)
            let child = Process(); child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            child.arguments = [root.path, "--restore"]; try child.run(); child.waitUntilExit()
            try checks.expect("Separate restoration process exits successfully", child.terminationStatus == 0)
        }
    }
} catch { failure = String(describing: error) }
NotificationCenter.default.removeObserver(token)
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": becameActive || app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": observation, "youtube": "offline driver; production IFrame compiled, not connected"]
let name = CommandLine.arguments.contains("--restore") ? "native-restore.json" : "native-module.json"
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent(name))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
