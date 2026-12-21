import AppKit
@testable import TasksUI

let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1]); try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks(); var errorText = ""
// Hover is driven by synthetic events; the real pointer is wherever Ángel left it.
TaskRowView.pointer = { _ in nil }
do {
    try groupingChecks(checks); try textChecks(checks); try parsingChecks(checks); try tokenChecks(checks)
    try interactionChecks(checks); try accessibilityChecks(checks); try projectChecks(checks); try groupedBandejaChecks(root, checks); try unifiedLocateChecks(root, checks); try actionChecks(root, checks); try performanceChecks(checks); try detailChecks(root, checks); try visualChecks(root, checks); try runningChecks(root, checks); try scrollChecks(root, checks)
} catch { errorText = String(describing: error) }
let report: [String: Any] = ["passed": errorText.isEmpty, "checks": checks.values, "error": errorText,
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true], "services": "presentation only; no network, keychain or files besides the PNG renders"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
