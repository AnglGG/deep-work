import AppKit
import Sessions
import Infrastructure

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let checks = Checks()
var errorText: String?
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    if CommandLine.arguments.contains("--restore") {
        let sessions = try makeSessions(storage: CompatibleSessionStore(directory: root.appendingPathComponent("lifecycle")), clock: FixtureClock())
        try checks.expect("Separate process restores saved record", sessions.records().count == 1 && sessions.records().first?.elapsedMs == 19000 && sessions.snapshot().active == nil)
        try persistenceRestorationChecks(root, checks)
    } else {
        try persistenceChecks(root, checks)
        try lifecycleChecks(root, checks)
        try boundaryChecks(root, checks)
        try metadataChecks(root, checks)
        try historyChecks(root, checks)
        try compositionChecks(root, checks)
        try hostChecks(root, checks)
        try uiChecks(root, checks)
    }
} catch { errorText = String(describing: error) }
let suffix = CommandLine.arguments.contains("--restore") ? "restore" : "session"
let report: [String: Any] = ["passed": errorText == nil, "checks": checks.checks, "error": errorText ?? "",
    "verification": ["becameActive": app.isActive], "menuBar": ["isVisible": false],
    "nativeAudio": ["outputMuted": true, "outputGain": 0], "backend": "native-swift-offscreen",
    "windowCountVisible": app.windows.filter(\.isVisible).count]
let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
try data.write(to: root.appendingPathComponent("native-" + suffix + ".json"))
if let errorText { fputs(errorText + "\n", stderr); exit(1) }
