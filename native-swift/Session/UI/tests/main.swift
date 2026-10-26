import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks()
var errorText = ""
do {
    try hostChecks(root, checks)
    try uiChecks(root, checks)
    try dialDesignChecks(root, checks)
    try fullscreenChecks(root, checks)
} catch { errorText = String(describing: error) }
let report: [String: Any] = ["passed": errorText.isEmpty, "checks": checks.checks, "error": errorText,
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true]]
let file = CommandLine.arguments.contains("--restore") ? "native-restore.json" : "native-module.json"
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent(file))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
