import AppKit
import AssistantDomain
import MotionSystem
@testable import AssistantUI

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
// Hidden windows: motion stays off so renders show final frames.
Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in false })
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let checks = Checks()
var failure = ""
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try wordingChecks(checks)
    try listChecks(checks)
    try styleChecks(checks)
    try composerChecks(checks)
    try visualChecks(root, checks)
} catch { failure = String(describing: error) }
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true, "engine": "none"],
    "effects": "AppKit views in hidden windows; no CLI, network, keychain or file access beyond the run directory"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
