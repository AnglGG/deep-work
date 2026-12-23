import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks()
var errorText = ""
do {
    if CommandLine.arguments.contains("--restore") { try persistenceRestorationChecks(root, checks) }
    else {
        try persistenceChecks(root, checks)
        // Another process opens what this one wrote.
        let child = Process(); child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); child.arguments = [root.path, "--restore"]
        try child.run(); child.waitUntilExit()
        try checks.expect("The document reopens in a fresh process", child.terminationStatus == 0)
    }
} catch { errorText = String(describing: error) }
let report: [String: Any] = ["passed": errorText.isEmpty, "checks": checks.checks, "error": errorText,
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true]]
let file = CommandLine.arguments.contains("--restore") ? "native-restore.json" : "native-module.json"
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent(file))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
